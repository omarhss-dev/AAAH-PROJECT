"""
Remédiation: Scale Out — Ajoute une instance à l'ASG
Cas d'usage: CPU > 80% pendant 5 minutes
"""
import logging
import boto3
from botocore.exceptions import ClientError
from agent.config import AWS_REGION, SSM_CPU_DIAGNOSTIC_DOCUMENT
from agent.remediation.instance_lookup import get_running_instance_ids

logger = logging.getLogger(__name__)


class ScaleOutRemediation:
    def __init__(self, region: str = AWS_REGION):
        self.asg_client = boto3.client("autoscaling", region_name=region)
        self.ssm_client = boto3.client("ssm", region_name=region)
        self.ec2_client = boto3.client("ec2", region_name=region)

    def _trigger_cpu_diagnostic(self, asg_name: str) -> None:
        """
        Déclenche le runbook de diagnostic CPU en best-effort (fire-and-forget).
        Ne doit jamais bloquer ni faire échouer le scale-out réel : la capture
        de contexte RCA est secondaire par rapport à la remédiation immédiate.
        """
        try:
            instances = get_running_instance_ids(self.ec2_client, asg_name)
            if not instances:
                return

            response = self.ssm_client.start_automation_execution(
                DocumentName=SSM_CPU_DIAGNOSTIC_DOCUMENT,
                Parameters={"InstanceIds": instances}
            )
            logger.info(
                f"🩺 CPU diagnostic runbook started: "
                f"{response['AutomationExecutionId']}"
            )
        except ClientError as e:
            logger.warning(f"CPU diagnostic runbook failed to start (non-blocking): {e}")

    def execute(self, asg_name: str, scale_by: int = 1) -> dict:
        """
        Augmente la capacité désirée de l'ASG.
        
        Args:
            asg_name: Nom de l'Auto Scaling Group
            scale_by: Nombre d'instances à ajouter (défaut: 1)
            
        Returns:
            dict: Résultat de l'action
        """
        logger.info(f"📈 Scaling out ASG '{asg_name}' by {scale_by} instance(s)")

        # Capture de contexte RCA en parallèle, non-bloquant
        self._trigger_cpu_diagnostic(asg_name)

        try:
            # Récupérer la capacité actuelle
            current = self.asg_client.describe_auto_scaling_groups(
                AutoScalingGroupNames=[asg_name]
            )["AutoScalingGroups"][0]
            
            current_desired = current["DesiredCapacity"]
            current_max = current["MaxSize"]
            new_desired = min(current_desired + scale_by, current_max)

            if new_desired == current_desired:
                logger.warning(
                    f"⚠️ Cannot scale out: already at max capacity ({current_max})"
                )
                return {
                    "success": False,
                    "action": "scale_out",
                    "reason": f"Already at max capacity ({current_max})",
                    "current_desired": current_desired,
                    "new_desired": current_desired
                }

            # Exécuter le scale out
            self.asg_client.set_desired_capacity(
                AutoScalingGroupName=asg_name,
                DesiredCapacity=new_desired
            )

            logger.info(
                f"✅ Scale out successful: {current_desired} → {new_desired}"
            )

            return {
                "success": True,
                "action": "scale_out",
                "asg_name": asg_name,
                "previous_desired": current_desired,
                "new_desired": new_desired,
                "message": f"Desired capacity increased from {current_desired} to {new_desired}"
            }

        except ClientError as e:
            logger.error(f"❌ Scale out failed: {e}")
            return {
                "success": False,
                "action": "scale_out",
                "error": str(e),
                "asg_name": asg_name
            }