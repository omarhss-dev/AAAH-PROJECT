"""
Remédiation: Rollback — Diagnostic + mitigation via runbook SSM, log d'audit
Cas d'usage: Taux d'erreur 5xx > 5%

NOTE: Un vrai rollback de déploiement interagirait avec CodeDeploy/EKS/ECS
(rollout undo, force new deployment avec ancienne task definition). Ce PoC
n'a pas de pipeline de déploiement versionné à faire rollback : le runbook
SSM `error-diagnostic` capture donc les erreurs applicatives puis applique
une mitigation immédiate (restart du service), et l'événement est journalisé
dans CloudWatch Logs comme trace d'audit du déclenchement.
"""
import logging
import boto3
from datetime import datetime, timezone
from botocore.exceptions import ClientError
from agent.config import AWS_REGION, ENVIRONMENT, SSM_ERROR_DIAGNOSTIC_DOCUMENT
from agent.remediation.instance_lookup import get_running_instance_ids
from agent.remediation.ssm_automation import start_and_wait

logger = logging.getLogger(__name__)


class RollbackRemediation:
    def __init__(self, region: str = AWS_REGION):
        self.cw_logs = boto3.client("logs", region_name=region)
        self.ssm_client = boto3.client("ssm", region_name=region)
        self.ec2_client = boto3.client("ec2", region_name=region)
        self.log_group = f"/aaah/{ENVIRONMENT}/rollback"
        self.timeout = 180  # 3 minutes max pour le runbook de mitigation

    def _ensure_log_group(self):
        """Crée le log group s'il n'existe pas."""
        try:
            self.cw_logs.create_log_group(logGroupName=self.log_group)
            logger.info(f"Created log group: {self.log_group}")
        except ClientError as e:
            if e.response["Error"]["Code"] != "ResourceAlreadyExistsException":
                raise

    def _log_rollback_event(self, details: dict):
        """Enregistre l'événement de rollback dans CloudWatch Logs (audit trail)."""
        self._ensure_log_group()

        log_stream = f"rollback-{datetime.now(timezone.utc).strftime('%Y%m%d-%H%M%S')}"

        event = {
            "timestamp": datetime.now(timezone.utc).isoformat(),
            "action": "ROLLBACK_INITIATED",
            "reason": "High 5xx error rate detected",
            "details": details,
            "note": "PoC: mitigation via runbook SSM (restart). Rollback CodeDeploy/ECS/EKS hors scope."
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

    def execute(
        self,
        asg_name: str,
        alb_arn_suffix: str,
        error_rate: float,
        error_count: int
    ) -> dict:
        """
        Capture les erreurs applicatives puis applique une mitigation
        immédiate via le runbook SSM `error-diagnostic`, et journalise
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
            f"⏪ Initiating rollback mitigation "
            f"(asg={asg_name}, error_rate={error_rate}%, errors={error_count})"
        )

        details = {
            "asg_name": asg_name,
            "alb_arn_suffix": alb_arn_suffix,
            "error_rate_percent": error_rate,
            "error_count": error_count,
            "triggered_by": "aaah-high-error-rate alarm"
        }

        try:
            self._log_rollback_event(details)

            instances = get_running_instance_ids(self.ec2_client, asg_name)
            if not instances:
                return {
                    "success": False,
                    "action": "rollback_deployment",
                    "reason": "No running instances found in ASG",
                    "details": details,
                    "log_group": self.log_group
                }

            mitigation_result = start_and_wait(
                self.ssm_client,
                document_name=SSM_ERROR_DIAGNOSTIC_DOCUMENT,
                parameters={"InstanceIds": instances},
                timeout=self.timeout
            )

            result = {
                "success": mitigation_result["success"],
                "action": "rollback_deployment",
                "message": (
                    "Error logs captured and service mitigated via SSM runbook. "
                    "Full deployment rollback (CodeDeploy/ECS/EKS) is out of scope for this PoC."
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
