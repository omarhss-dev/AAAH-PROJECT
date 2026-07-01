"""
Notification Slack — Envoie un message structuré sur un channel
utilise un Webhook URL stocke dans AWS Secrets Manager.
"""
import json
import logging
import boto3
import urllib.request
import urllib.error
from botocore.exceptions import ClientError
from agent.config import AWS_REGION

logger = logging.getLogger(__name__)


class SlackNotifier:
    def __init__(self, secret_name: str, region: str = AWS_REGION):
        self.secret_name = secret_name
        self.secrets_client = boto3.client("secretsmanager", region_name=region)
        self.webhook_url = None

    def _get_webhook_url(self) -> str | None:
        """
        Récupère le webhook URL depuis Secrets Manager.
        Retourne None si le secret n'existe pas encore (graceful degradation).
        """
        if self.webhook_url:
            return self.webhook_url

        try:
            response = self.secrets_client.get_secret_value(
                SecretId=self.secret_name
            )
            
            # Le secret peut être une string directe ou un JSON
            if "SecretString" in response:
                secret_str = response["SecretString"]
                try:
                    secret_data = json.loads(secret_str)
                    self.webhook_url = secret_data.get("webhook_url", secret_str)
                except json.JSONDecodeError:
                    self.webhook_url = secret_str
                
                logger.info("Slack webhook URL loaded from Secrets Manager")
                return self.webhook_url

        except ClientError as e:
            if e.response["Error"]["Code"] == "ResourceNotFoundException":
                logger.warning(
                    f"Slack secret '{self.secret_name}' not found — "
                    f"notifications disabled. Create the secret to enable."
                )
            else:
                logger.error(f"Error fetching Slack secret: {e}")
            
        return None

    def send(self, message: dict) -> bool:
        """
        Envoie un message Slack via webhook.
        
        Args:
            message: Payload Slack (format Blocks API)
            
        Returns:
            bool: True si envoyé avec succès, False sinon
        """
        webhook_url = self._get_webhook_url()
        if not webhook_url:
            logger.info("Slack notification skipped (no webhook configured)")
            return False

        try:
            payload = json.dumps(message).encode("utf-8")
            req = urllib.request.Request(
                webhook_url,
                data=payload,
                headers={"Content-Type": "application/json"}
            )
            
            with urllib.request.urlopen(req, timeout=10) as response:
                if response.status == 200:
                    logger.info("✅ Slack notification sent successfully")
                    return True
                else:
                    logger.error(f"Slack returned status {response.status}")
                    return False

        except urllib.error.URLError as e:
            logger.error(f"Slack webhook request failed: {e}")
            return False
        except Exception as e:
            logger.error(f"Unexpected error sending Slack notification: {e}")
            return False

    def notify_incident(
        self,
        incident: dict,
        diagnostic: dict,
        action_result: dict
    ) -> bool:
        """
        Construit et envoie un message Slack formaté pour un incident.
        """
        # Déterminer la couleur/emoji selon le résultat
        action = action_result.get("action", "no_action")
        success = action_result.get("success", False)
        
        status_emoji = "✅" if success else "⚠️"
        if action == "no_action":
            status_emoji = "👁️"
        
        # Mapping des noms d'actions pour l'affichage
        action_labels = {
            "scale_out": "Scale Out (+1 instance)",
            "restart_service": "Restart Service (SSM)",
            "rollback_deployment": "Rollback Deploiement",
            "no_action": "Aucune action (surveillance)"
        }
        
        action_label = action_labels.get(action, action)
        
        # Construire le message en format Blocks
        message = {
            "text": f"🚨 AAAH Incident: {incident.get('alarm_name', 'unknown')}",
            "blocks": [
                {
                    "type": "header",
                    "text": {
                        "type": "plain_text",
                        "text": "🚨 AAAH — Incident Detecte et Traite"
                    }
                },
                {
                    "type": "section",
                    "fields": [
                        {
                            "type": "mrkdwn",
                            "text": f"*Alarme:*\n{incident.get('alarm_name', 'N/A')}"
                        },
                        {
                            "type": "mrkdwn",
                            "text": f"*Ressource:*\n`{incident.get('resource_id', 'N/A')}`"
                        },
                        {
                            "type": "mrkdwn",
                            "text": f"*Cause racine:*\n{diagnostic.get('root_cause', 'N/A')}"
                        },
                        {
                            "type": "mrkdwn",
                            "text": f"*Confiance:*\n{diagnostic.get('confidence', 0) * 100:.0f}%"
                        }
                    ]
                },
                {
                    "type": "divider"
                },
                {
                    "type": "section",
                    "fields": [
                        {
                            "type": "mrkdwn",
                            "text": f"{status_emoji} *Action:*\n{action_label}"
                        },
                        {
                            "type": "mrkdwn",
                            "text": f"*Heure:*\n{incident.get('timestamp', 'N/A')}"
                        }
                    ]
                },
                {
                    "type": "section",
                    "text": {
                        "type": "mrkdwn",
                        "text": f"💡 *Raisonnement IA:*\n> {diagnostic.get('reasoning', 'N/A')}"
                    }
                }
            ]
        }
        
        # Ajouter les preuves si disponibles
        evidence = diagnostic.get("evidence", [])
        if evidence:
            evidence_text = "\n".join(f"• {e}" for e in evidence[:5])
            message["blocks"].append({
                "type": "context",
                "elements": [
                    {
                        "type": "mrkdwn",
                        "text": f"🔍 *Preuves:*\n{evidence_text}"
                    }
                ]
            })
        
        return self.send(message)