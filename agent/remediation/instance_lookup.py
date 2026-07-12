"""
Résolution des instances EC2 cibles pour les runbooks SSM.
Partagé par les remédiations qui doivent cibler les instances d'un ASG.
"""
import logging
from botocore.exceptions import ClientError

logger = logging.getLogger(__name__)


def get_running_instance_ids(ec2_client, asg_name: str) -> list[str]:
    """
    Liste les instances "running" appartenant à un Auto Scaling Group.

    Pour le PoC, on cible TOUTES les instances de l'ASG (en production,
    on filtrerait sur les instances unhealthy uniquement).
    """
    try:
        response = ec2_client.describe_instances(
            Filters=[
                {"Name": "tag:aws:autoscaling:groupName", "Values": [asg_name]},
                {"Name": "instance-state-name", "Values": ["running"]}
            ]
        )

        instances = [
            inst["InstanceId"]
            for reservation in response.get("Reservations", [])
            for inst in reservation.get("Instances", [])
        ]

        logger.info(f"Found {len(instances)} running instances in ASG '{asg_name}'")
        return instances

    except ClientError as e:
        logger.error(f"Failed to list instances for ASG '{asg_name}': {e}")
        return []
