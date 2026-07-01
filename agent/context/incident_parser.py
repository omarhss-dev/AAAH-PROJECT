"""
Parsing des événements SNS provenant de CloudWatch Alarms
"""
import logging
import json
from agent.config import ASG_NAME, ALARM_TO_ACTION

logger = logging.getLogger(__name__)

def parse_sns_event(event: dict) -> dict:
    sns_message = event.get("Records", [{}])[0].get("Sns", {}).get("Message", "{}")
    
    # Parser le JSON du message CloudWatch
    try:
        alarm_data = json.loads(sns_message) if isinstance(sns_message, str) else sns_message
    except json.JSONDecodeError:
        logger.error(f"Failed to parse SNS message: {sns_message}")
        alarm_data = {}
    
    alarm_name = alarm_data.get("AlarmName", "unknown")
    
    # Déterminer le type d'action
    action_type = ALARM_TO_ACTION.get(alarm_name, "unknown")
    
    # Déterminer la ressource affectée
    resource_id = _extract_resource_id(alarm_data, action_type)
    
    incident = {
        "alarm_name": alarm_name,
        "alarm_arn": alarm_data.get("AlarmArn", ""),
        "state": alarm_data.get("NewStateValue", "UNKNOWN"),
        "old_state": alarm_data.get("OldStateValue", "UNKNOWN"),
        "action_type": action_type,
        "resource_id": resource_id,
        "timestamp": alarm_data.get("StateChangeTime", ""),
        "message": alarm_data,
    }
    
    logger.info(f"Parsed incident: {incident}")
    return incident

def _extract_resource_id(alarm_data: dict, action_type: str) -> str:
    """
    Extrait l'ID de la ressource affectée selon le type d'alarme.
    """
    dimensions = alarm_data.get("Trigger", {}).get("Dimensions", [])
    
    for dim in dimensions:
        if dim.get("name") == "AutoScalingGroupName":
            return dim.get("value", ASG_NAME)
    
    # Pour les alarmes ALB, on retourne le nom de l'ASG par défaut
    # (l'action SSM devra lister les instances unhealthy)
    return ASG_NAME