"""
Gestionnaire de Cooldown Lock via DynamoDB
Évite le flapping : empêche les remédiations répétées
"""
import time
import boto3
import logging
from botocore.exceptions import ClientError
from agent.config import DYNAMODB_TABLE_NAME, COOLDOWN_DURATIONS

logger = logging.getLogger(__name__)

class CooldownLockManager:
    def __init__(self, table_name: str = DYNAMODB_TABLE_NAME):
        self.dynamodb = boto3.resource("dynamodb")
        self.table = self.dynamodb.Table(table_name)
    
    def acquire_lock(
        self, 
        alarm_name: str, 
        resource_id: str, 
        action_type: str
    ) -> bool:
        """
        Tente d'acquérir un lock de cooldown.
        
        Args:
            alarm_name: Nom de l'alarme (ex: "aaah-cpu-high")
            resource_id: ID de la ressource (ex: "aaah-poc-asg")
            action_type: Type d'action (ex: "scale-out")
            
        Returns:
            True si le lock est acquis (première remédiation)
            False si déjà en cooldown (flapping détecté)
        """
        lock_id = f"{alarm_name}:{resource_id}"
        current_time = int(time.time())
        cooldown_seconds = COOLDOWN_DURATIONS.get(action_type, 300)
        expires_at = current_time + cooldown_seconds
        
        try:
            # Tente de créer l'entrée (ConditionExpression empêche l'écrasement)
            self.table.put_item(
                Item={
                    "lock_id": lock_id,
                    "created_at": current_time,
                    "expires_at": expires_at,
                    "action_type": action_type,
                    "alarm_name": alarm_name,
                    "resource_id": resource_id,
                },
                ConditionExpression="attribute_not_exists(lock_id)"
            )
            logger.info(
                f"✅ Lock acquired: {lock_id} "
                f"(cooldown: {cooldown_seconds}s)"
            )
            return True
            
        except ClientError as e:
            if e.response["Error"]["Code"] == "ConditionalCheckFailedException":
                # Lock existe déjà → en cooldown
                logger.warning(
                    f"⏳ Cooldown active: {lock_id} "
                    f"(flapping prevented)"
                )
                return False
            raise
    
    def release_lock(self, alarm_name: str, resource_id: str) -> None:
        """
        Libère manuellement un lock (utile si on veut forcer une remédiation).
        En général, on laisse le TTL gérer l'expiration.
        """
        lock_id = f"{alarm_name}:{resource_id}"
        try:
            self.table.delete_item(Key={"lock_id": lock_id})
            logger.info(f"🔓 Lock released: {lock_id}")
        except ClientError as e:
            logger.error(f"❌ Failed to release lock {lock_id}: {e}")
    
    def get_lock_info(self, alarm_name: str, resource_id: str) -> dict | None:
        """
        Récupère les informations d'un lock existant.
        """
        lock_id = f"{alarm_name}:{resource_id}"
        try:
            response = self.table.get_item(Key={"lock_id": lock_id})
            return response.get("Item")
        except ClientError as e:
            logger.error(f"❌ Failed to get lock info {lock_id}: {e}")
            return None