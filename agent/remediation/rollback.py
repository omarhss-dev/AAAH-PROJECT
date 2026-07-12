"""
Remédiation: Rollback — Rollback ASG réel si un déploiement récent est
suspecté, sinon mitigation via runbook SSM. Log d'audit CloudWatch dans
tous les cas.
Cas d'usage: Taux d'erreur 5xx > 5%

Mécanisme de rollback : le projet n'a pas de pipeline CodeDeploy/ECS/EKS,
mais l'ASG a un Launch Template versionné et un instance_refresh Rolling
déjà configuré (terraform/modules/asg/main.tf). Le "déploiement" est donc
une nouvelle version de Launch Template, et le rollback consiste à
repointer l'ASG sur la dernière version connue saine (paramètre SSM
`SSM_LAST_GOOD_LT_VERSION_PARAM`) puis à déclencher le remplacement
rolling des instances. Si la version courante correspond déjà à la
référence saine (pas de déploiement suspect), on retombe sur la
mitigation existante : capture des logs d'erreur + restart via le
runbook SSM `error-diagnostic`.
"""
import logging
import boto3
from datetime import datetime, timezone
from botocore.exceptions import ClientError
from agent.config import (
    AWS_REGION,
    ENVIRONMENT,
    SSM_ERROR_DIAGNOSTIC_DOCUMENT,
    SSM_LAST_GOOD_LT_VERSION_PARAM,
)
from agent.remediation.instance_lookup import get_running_instance_ids
from agent.remediation.ssm_automation import start_and_wait

logger = logging.getLogger(__name__)


class RollbackRemediation:
    def __init__(self, region: str = AWS_REGION):
        self.cw_logs = boto3.client("logs", region_name=region)
        self.ssm_client = boto3.client("ssm", region_name=region)
        self.ec2_client = boto3.client("ec2", region_name=region)
        self.asg_client = boto3.client("autoscaling", region_name=region)
        self.log_group = f"/aaah/{ENVIRONMENT}/rollback"
        self.mitigation_timeout = 180  # 3 minutes max pour le runbook de mitigation

    def _ensure_log_group(self):
        """Crée le log group s'il n'existe pas."""
        try:
            self.cw_logs.create_log_group(logGroupName=self.log_group)
            logger.info(f"Created log group: {self.log_group}")
        except ClientError as e:
            if e.response["Error"]["Code"] != "ResourceAlreadyExistsException":
                raise

    def _log_rollback_event(self, event_type: str, details: dict):
        """Enregistre l'événement de rollback dans CloudWatch Logs (audit trail)."""
        self._ensure_log_group()

        log_stream = f"rollback-{datetime.now(timezone.utc).strftime('%Y%m%d-%H%M%S')}"

        event = {
            "timestamp": datetime.now(timezone.utc).isoformat(),
            "action": event_type,
            "reason": "High 5xx error rate detected",
            "details": details,
        }

        self.cw_logs.put_log_events(
            logGroupName=self.log_group,
            logStreamName=log_stream,
            logEvents=[
                {
                    "timestamp": int(datetime.now(timezone.utc).timestamp() * 1000),
                    "message": str(event)
                }
            ]
        )

        logger.info(f"Rollback event logged to {self.log_group}/{log_stream}")

    def _get_current_launch_template(self, asg_name: str) -> dict | None:
        """Récupère le Launch Template (id + version) actuellement utilisé par l'ASG."""
        response = self.asg_client.describe_auto_scaling_groups(
            AutoScalingGroupNames=[asg_name]
        )
        groups = response.get("AutoScalingGroups", [])
        if not groups:
            return None
        return groups[0].get("LaunchTemplate")

    def _get_last_good_version(self) -> str | None:
        """
        Lit la dernière version de Launch Template validée comme saine.
        Retourne None si le paramètre n'existe pas (pas de référence connue).
        """
        try:
            response = self.ssm_client.get_parameter(Name=SSM_LAST_GOOD_LT_VERSION_PARAM)
            return response["Parameter"]["Value"]
        except ClientError as e:
            if e.response["Error"]["Code"] == "ParameterNotFound":
                logger.warning(
                    f"No last-good-version parameter found "
                    f"({SSM_LAST_GOOD_LT_VERSION_PARAM}) — no rollback reference available"
                )
                return None
            raise

    def _perform_asg_rollback(self, asg_name: str, launch_template_id: str, target_version: str) -> dict:
        """
        Repointe l'ASG sur la version de Launch Template connue saine et
        déclenche un instance_refresh rolling pour remplacer les instances.
        """
        self.asg_client.update_auto_scaling_group(
            AutoScalingGroupName=asg_name,
            LaunchTemplate={
                "LaunchTemplateId": launch_template_id,
                "Version": target_version
            }
        )
        logger.info(f"ASG '{asg_name}' repointed to Launch Template version {target_version}")

        refresh_response = self.asg_client.start_instance_refresh(
            AutoScalingGroupName=asg_name,
            Preferences={
                "MinHealthyPercentage": 50,
                "InstanceWarmup": 60
            }
        )
        instance_refresh_id = refresh_response["InstanceRefreshId"]
        logger.info(f"Instance refresh started: {instance_refresh_id}")

        return {"instance_refresh_id": instance_refresh_id}

    def _run_mitigation(self, instances: list[str]) -> dict:
        """Capture les erreurs applicatives et mitige via le runbook SSM (restart)."""
        return start_and_wait(
            self.ssm_client,
            document_name=SSM_ERROR_DIAGNOSTIC_DOCUMENT,
            parameters={"InstanceIds": instances},
            timeout=self.mitigation_timeout
        )

    def execute(
        self,
        asg_name: str,
        alb_arn_suffix: str,
        error_rate: float,
        error_count: int
    ) -> dict:
        """
        Décide entre un vrai rollback ASG (si un déploiement récent est
        suspecté) et une mitigation via runbook SSM, puis journalise
        l'événement dans CloudWatch Logs.

        Args:
            asg_name: Nom de l'Auto Scaling Group ciblé
            alb_arn_suffix: Suffixe ARN de l'ALB
            error_rate: Taux d'erreur détecté (%)
            error_count: Nombre d'erreurs 5xx

        Returns:
            dict: Résultat de l'action
        """
        logger.info(
            f"⏪ Evaluating rollback for ASG '{asg_name}' "
            f"(error_rate={error_rate}%, errors={error_count})"
        )

        details = {
            "asg_name": asg_name,
            "alb_arn_suffix": alb_arn_suffix,
            "error_rate_percent": error_rate,
            "error_count": error_count,
            "triggered_by": "aaah-high-error-rate alarm"
        }

        try:
            current_lt = self._get_current_launch_template(asg_name)
            if not current_lt:
                self._log_rollback_event("ROLLBACK_SKIPPED", details)
                return {
                    "success": False,
                    "action": "rollback_deployment",
                    "reason": f"ASG '{asg_name}' not found or has no Launch Template",
                    "details": details,
                    "log_group": self.log_group
                }

            current_version = current_lt["Version"]
            last_good_version = self._get_last_good_version()
            details["current_lt_version"] = current_version
            details["last_good_lt_version"] = last_good_version

            if last_good_version and current_version != last_good_version:
                # Déploiement suspect : rollback réel de l'ASG
                self._log_rollback_event("ROLLBACK_INITIATED", details)

                rollback_info = self._perform_asg_rollback(
                    asg_name, current_lt["LaunchTemplateId"], last_good_version
                )

                result = {
                    "success": True,
                    "action": "rollback_deployment",
                    "rollback_performed": True,
                    "previous_version": current_version,
                    "target_version": last_good_version,
                    "message": (
                        f"ASG rolled back from Launch Template version "
                        f"{current_version} to {last_good_version} (instance refresh "
                        f"{rollback_info['instance_refresh_id']} in progress)"
                    ),
                    "details": details,
                    "log_group": self.log_group,
                    **rollback_info
                }
                logger.info("✅ ASG rollback initiated")
                return result

            # Pas de déploiement suspect (ou pas de référence connue) :
            # mitigation via capture de logs + restart
            self._log_rollback_event("MITIGATION_INITIATED", details)

            instances = get_running_instance_ids(self.ec2_client, asg_name)
            if not instances:
                return {
                    "success": False,
                    "action": "rollback_deployment",
                    "rollback_performed": False,
                    "reason": "No running instances found in ASG",
                    "details": details,
                    "log_group": self.log_group
                }

            mitigation_result = self._run_mitigation(instances)

            result = {
                "success": mitigation_result["success"],
                "action": "rollback_deployment",
                "rollback_performed": False,
                "message": (
                    "No suspect deployment detected — error logs captured and service "
                    "mitigated via SSM runbook instead of an ASG rollback."
                ),
                "details": details,
                "log_group": self.log_group,
                "mitigation_runbook": mitigation_result
            }

            if result["success"]:
                logger.info("✅ Rollback mitigation runbook completed")
            else:
                logger.error(f"❌ Rollback mitigation runbook failed: {mitigation_result.get('status')}")

            return result

        except ClientError as e:
            logger.error(f"❌ Rollback failed: {e}")
            return {
                "success": False,
                "action": "rollback_deployment",
                "error": str(e),
                "details": details
            }
