"""
Remédiation: Rollback — Simule un rollback de déploiement
Cas d'usage: Taux d'erreur 5xx > 5%

NOTE: Dans un vrai système, le rollback interagirait avec:
- CodeDeploy (deployment rollback)
- EKS (kubectl rollout undo)
- ECS (force new deployment avec ancienne task definition)

Pour ce PoC, on simule en:
1. Enregistrant l'action dans CloudWatch Logs
2. Notifiant l'équipe (via Slack/Jira plus tard)
3. Marquant l'alarme comme traitée
"""
import logging
import boto3
from datetime import datetime, timezone
from botocore.exceptions import ClientError
from agent.config import AWS_REGION, PROJECT_NAME, ENVIRONMENT

logger = logging.getLogger(__name__)


class RollbackRemediation:
    def __init__(self, region: str = AWS_REGION):
        self.cw_logs = boto3.client("logs", region_name=region)
        self.log_group = f"/aaah/{ENVIRONMENT}/rollback"

    def _ensure_log_group(self):
        """Crée le log group s'il n'existe pas."""
        try:
            self.cw_logs.create_log_group(logGroupName=self.log_group)
            logger.info(f"Created log group: {self.log_group}")
        except ClientError as e:
            if e.response["Error"]["Code"] != "ResourceAlreadyExistsException":
                raise

    def _log_rollback_event(self, details: dict):
        """Enregistre l'événement de rollback dans CloudWatch Logs."""
        self._ensure_log_group()

        log_stream = f"rollback-{datetime.now(timezone.utc).strftime('%Y%m%d-%H%M%S')}"

        event = {
            "timestamp": datetime.now(timezone.utc).isoformat(),
            "action": "ROLLBACK_INITIATED",
            "reason": "High 5xx error rate detected",
            "details": details,
            "note": "POC SIMULATION - In production, this would trigger CodeDeploy/ECS/EKS rollback"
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
        alb_arn_suffix: str,
        error_rate: float,
        error_count: int
    ) -> dict:
        """
        Simule un rollback de déploiement.
        
        Args:
            alb_arn_suffix: Suffixe ARN de l'ALB
            error_rate: Taux d'erreur détecté (%)
            error_count: Nombre d'erreurs 5xx
            
        Returns:
            dict: Résultat de l'action (simulé)
        """
        logger.info(
            f"⏪ Initiating rollback simulation "
            f"(error_rate={error_rate}%, errors={error_count})"
        )

        details = {
            "alb_arn_suffix": alb_arn_suffix,
            "error_rate_percent": error_rate,
            "error_count": error_count,
            "triggered_by": "aaah-high-error-rate alarm"
        }

        try:
            # Logger l'événement
            self._log_rollback_event(details)

            # En production, ici on ferait:
            # - CodeDeploy: create_deployment(previous_revision)
            # - ECS: update_service(force_new_deployment=true, task_definition=old_arn)
            # - EKS: kubectl rollout undo deployment/app

            result = {
                "success": True,
                "action": "rollback_deployment",
                "simulated": True,
                "message": (
                    "Rollback SIMULATED and logged. "
                    "In production, this would trigger actual deployment rollback "
                    "via CodeDeploy/ECS/EKS."
                ),
                "details": details,
                "log_group": self.log_group
            }

            logger.info(f"✅ Rollback simulation completed")
            return result

        except ClientError as e:
            logger.error(f"❌ Rollback failed: {e}")
            return {
                "success": False,
                "action": "rollback_deployment",
                "error": str(e),
                "details": details
            }