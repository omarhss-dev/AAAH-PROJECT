"""
Remédiation: Restart Service — Exécute le runbook SSM Automation de restart
Cas d'usage: Health check ALB en échec (Service Down)
"""
import logging
import boto3
from agent.config import AWS_REGION, SSM_RESTART_DOCUMENT
from agent.remediation.instance_lookup import get_running_instance_ids
from agent.remediation.ssm_automation import start_and_wait

logger = logging.getLogger(__name__)


class RestartServiceRemediation:
    def __init__(self, region: str = AWS_REGION):
        self.ssm_client = boto3.client("ssm", region_name=region)
        self.ec2_client = boto3.client("ec2", region_name=region)
        self.timeout = 300  # 5 minutes max pour attendre le résultat du runbook

    def execute(self, asg_name: str) -> dict:
        """
        Exécute le runbook SSM Automation de restart sur toutes les
        instances de l'ASG (diagnostic -> restart -> vérification santé).

        Args:
            asg_name: Nom de l'Auto Scaling Group

        Returns:
            dict: Résultat de l'action
        """
        logger.info(f"🔄 Restarting service on ASG '{asg_name}' via runbook '{SSM_RESTART_DOCUMENT}'")

        # 1. Identifier les instances
        instances = get_running_instance_ids(self.ec2_client, asg_name)
        if not instances:
            return {
                "success": False,
                "action": "restart_service",
                "reason": "No running instances found in ASG"
            }

        # 2. Exécuter le runbook SSM Automation
        result = start_and_wait(
            self.ssm_client,
            document_name=SSM_RESTART_DOCUMENT,
            parameters={"InstanceIds": instances},
            timeout=self.timeout
        )
        result["action"] = "restart_service"
        result["asg_name"] = asg_name
        result["target_instances"] = instances

        if result["success"]:
            logger.info(f"✅ Service restart completed on {len(instances)} instance(s)")
            result["message"] = f"Service restarted on {len(instances)} instance(s)"
        else:
            logger.error(f"❌ Service restart runbook failed: {result.get('status')}")

        return result
