"""
Remédiation: Scale Out — Ajoute une instance à l'ASG
Cas d'usage: CPU > 80% pendant 5 minutes
"""
import logging
import boto3
from botocore.exceptions import ClientError
from agent.config import AWS_REGION

logger = logging.getLogger(__name__)


class ScaleOutRemediation:
    def __init__(self, region: str = AWS_REGION):
        self.asg_client = boto3.client("autoscaling", region_name=region)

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