"""
Remédiation: Restart Service — Redémarre l'app via SSM
Cas d'usage: Health check ALB en échec (Service Down)
"""
import time
import logging
import boto3
from botocore.exceptions import ClientError
from agent.config import AWS_REGION

logger = logging.getLogger(__name__)

# Document SSM par défaut pour exécuter des commandes shell
SSM_DOCUMENT = "AWS-RunShellScript"

# Commande pour redémarrer le service AAAH
RESTART_COMMAND = "systemctl restart aaah-app && sleep 2 && systemctl is-active aaah-app"


class RestartServiceRemediation:
    def __init__(self, region: str = AWS_REGION):
        self.ssm_client = boto3.client("ssm", region_name=region)
        self.ec2_client = boto3.client("ec2", region_name=region)
        self.timeout = 300  # 5 minutes max pour attendre le résultat

    def _get_unhealthy_instances(self, asg_name: str) -> list[str]:
        """
        Identifie les instances de l'ASG qui sont en état unhealthy.
        Pour le PoC, on restart TOUTES les instances de l'ASG
        (en production, on ciblerait uniquement les unhealthy).
        """
        try:
            response = self.ec2_client.describe_instances(
                Filters=[
                    {"Name": "tag:aws:autoscaling:groupName", "Values": [asg_name]},
                    {"Name": "instance-state-name", "Values": ["running"]}
                ]
            )

            instances = []
            for reservation in response.get("Reservations", []):
                for inst in reservation.get("Instances", []):
                    instances.append(inst["InstanceId"])

            logger.info(f"Found {len(instances)} running instances in ASG")
            return instances

        except ClientError as e:
            logger.error(f"Failed to list instances: {e}")
            return []

    def _execute_ssm_command(
        self,
        instance_ids: list[str],
        command: str
    ) -> dict:
        """
        Exécute une commande SSM sur les instances cibles.
        """
        logger.info(
            f"🔧 Executing SSM command on {len(instance_ids)} instance(s): {command[:50]}..."
        )

        try:
            # Envoyer la commande
            response = self.ssm_client.send_command(
                DocumentName=SSM_DOCUMENT,
                InstanceIds=instance_ids,
                Parameters={"commands": [command]},
                TimeoutSeconds=60,
                Comment="AAAH: Restart application service"
            )

            command_id = response["Command"]["CommandId"]
            logger.info(f"SSM Command sent: {command_id}")

            # Attendre le résultat
            return self._wait_for_command(command_id, len(instance_ids))

        except ClientError as e:
            logger.error(f"SSM command failed: {e}")
            return {
                "success": False,
                "error": str(e),
                "command_id": None
            }

    def _wait_for_command(
        self,
        command_id: str,
        expected_count: int,
        poll_interval: int = 5
    ) -> dict:
        """
        Attend que la commande SSM se termine et retourne le résultat.
        """
        start_time = time.time()
        results = {"success": True, "invocations": []}

        while time.time() - start_time < self.timeout:
            try:
                response = self.ssm_client.list_command_invocations(
                    CommandId=command_id,
                    Details=True
                )

                invocations = response.get("CommandInvocations", [])
                
                if len(invocations) >= expected_count:
                    # Tous les résultats sont disponibles
                    for inv in invocations:
                        instance_id = inv["InstanceId"]
                        status = inv["Status"]
                        
                        # Extraire la sortie de la commande
                        output = ""
                        if "CommandPlugins" in inv and inv["CommandPlugins"]:
                            output = inv["CommandPlugins"][0].get("Output", "")

                        success = status in ("Success", "InProgress")
                        results["invocations"].append({
                            "instance_id": instance_id,
                            "status": status,
                            "output": output[:500],  # Limiter la taille
                            "success": success
                        })

                        if not success:
                            results["success"] = False

                    results["command_id"] = command_id
                    return results

                time.sleep(poll_interval)

            except ClientError as e:
                logger.error(f"Error polling command: {e}")
                results["success"] = False
                results["error"] = str(e)
                return results

        # Timeout
        logger.error(f"Timeout waiting for SSM command {command_id}")
        results["success"] = False
        results["error"] = "Timeout waiting for command completion"
        results["command_id"] = command_id
        return results

    def execute(self, asg_name: str) -> dict:
        """
        Redémarre le service sur toutes les instances de l'ASG.
        
        Args:
            asg_name: Nom de l'Auto Scaling Group
            
        Returns:
            dict: Résultat de l'action
        """
        logger.info(f"🔄 Restarting service on ASG '{asg_name}'")

        # 1. Identifier les instances
        instances = self._get_unhealthy_instances(asg_name)
        if not instances:
            return {
                "success": False,
                "action": "restart_service",
                "reason": "No running instances found in ASG"
            }

        # 2. Exécuter le restart via SSM
        result = self._execute_ssm_command(instances, RESTART_COMMAND)
        result["action"] = "restart_service"
        result["asg_name"] = asg_name
        result["target_instances"] = instances

        if result["success"]:
            logger.info(f"✅ Service restart completed on {len(instances)} instance(s)")
            result["message"] = f"Service restarted on {len(instances)} instance(s)"
        else:
            logger.error(f"❌ Service restart failed")

        return result