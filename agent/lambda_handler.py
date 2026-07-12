"""
Point d'entrée Lambda — Orchestrateur AAAH v3 (FINAL)
Chaîne complète: SNS → Cooldown → Context → Bedrock → Action → Notify
"""
import json
import os
import logging
import traceback
from agent.cooldown.lock_manager import CooldownLockManager
from agent.context.incident_parser import parse_sns_event
from agent.context.cloudwatch_collector import CloudWatchCollector
from agent.ai.bedrock_client import BedrockClient
from agent.remediation.action_executor import ActionExecutor
from agent.notification.slack_notifier import SlackNotifier
from agent.history.actions_history import record_action
from agent.config import ALLOWED_ACTIONS, ASG_NAME

logger = logging.getLogger(__name__)

# Initialisation hors du handler (cold start optimization)
lock_manager = CooldownLockManager()
cw_collector = CloudWatchCollector()
bedrock_client = BedrockClient()
action_executor = ActionExecutor()

# Suffixes ALB/TG — variables d'environnement Lambda
ALB_ARN_SUFFIX = os.getenv("ALB_ARN_SUFFIX", "")
TG_ARN_SUFFIX = os.getenv("TG_ARN_SUFFIX", "")

# Slack notifier — graceful degradation si le secret n'existe pas
SLACK_SECRET_NAME = os.getenv("SLACK_WEBHOOK_SECRET", "")
slack_notifier = SlackNotifier(SLACK_SECRET_NAME) if SLACK_SECRET_NAME else None


def lambda_handler(event, context):
    """
    Handler principal Lambda
    """
    logger.info(f"🔔 Lambda invoked. RequestId: {context.aws_request_id}")

    incident = None
    diagnostic = None
    action_result = None

    try:
        # 1. Parser l'événement SNS
        incident = parse_sns_event(event)
        logger.info(
            f"📊 Incident: {incident['alarm_name']} "
            f"({incident['old_state']} → {incident['state']})"
        )

        # Ignorer les transitions non-ALARM
        if incident["state"] != "ALARM":
            logger.info(f"⏭️ Skipping non-ALARM state: {incident['state']}")
            return _response("SKIPPED", "Not an ALARM state", incident)

        # 2. Vérifier le cooldown
        if not lock_manager.acquire_lock(
            alarm_name=incident["alarm_name"],
            resource_id=incident["resource_id"],
            action_type=incident["action_type"]
        ):
            logger.info("⏳ Cooldown active — flapping prevented")
            record_action(incident, None, None, "SKIPPED")
            return _response("SKIPPED", "Cooldown active - flapping prevented", incident)

        # 3. Collecter le contexte
        logger.info("🔍 Collecting context from CloudWatch...")
        context_data = cw_collector.build_context(
            incident=incident,
            alb_arn_suffix=ALB_ARN_SUFFIX,
            tg_arn_suffix=TG_ARN_SUFFIX
        )
        logger.info(
            f"📋 Context: "
            f"{len(context_data.get('app_logs', []))} logs, "
            f"{len(context_data.get('cpu_metrics', []))} CPU pts, "
            f"{len(context_data.get('instances', []))} instances"
        )

        # 4. Appeler Bedrock pour le diagnostic
        logger.info("🧠 Calling Claude 3 for RCA...")
        diagnostic = bedrock_client.analyze_incident(incident, context_data)
        logger.info(
            f"🩺 Diagnostic: {diagnostic['root_cause_category']} "
            f"→ {diagnostic['recommended_action']} "
            f"(confidence: {diagnostic['confidence']})"
        )

        # 5. Valider l'action recommandée (WHITELIST STRICTE)
        recommended = diagnostic.get("recommended_action", "no_action")
        if recommended not in ALLOWED_ACTIONS:
            logger.warning(f"🚫 AI recommended unauthorized action '{recommended}' — blocked")
            recommended = "no_action"

        # Vérifier la confiance minimum
        if diagnostic.get("confidence", 0) < 0.5:
            logger.warning(f"⚠️ Low confidence ({diagnostic['confidence']}) — skipping")
            recommended = "no_action"

        # 6. Exécuter l'action de remédiation
        action_result = None
        if recommended != "no_action":
            logger.info(f"⚡ Executing remediation: {recommended}")
            action_result = action_executor.execute(
                action_type=recommended,
                incident=incident,
                diagnostic=diagnostic,
                context=context_data
            )
            if not action_result.get("success", False):
                logger.warning(
                    f"⚠️ Remediation issue: "
                    f"{action_result.get('error', action_result.get('message', ''))}"
                )
        else:
            logger.info("✋ No action taken")
            action_result = {
                "status": "NO_ACTION",
                "reason": diagnostic.get("reasoning", "Low confidence")
            }

        # 7. Notifier Slack
        if slack_notifier:
            try:
                slack_notifier.notify_incident(incident, diagnostic, action_result)
            except Exception as e:
                logger.error(f"Slack notification failed (non-blocking): {e}")

        # 8. Construire la réponse finale
        result = {
            "incident": {
                "alarm": incident.get("alarm_name"),
                "state": incident.get("state"),
                "resource": incident.get("resource_id"),
                "time": incident.get("timestamp")
            },
            "diagnostic": {
                "root_cause": diagnostic.get("root_cause_category"),
                "action": recommended,
                "confidence": diagnostic.get("confidence"),
                "reasoning": diagnostic.get("reasoning"),
            },
            "remediation": {
                "executed": recommended != "no_action",
                "success": action_result.get("success", False) if action_result else None,
                "details": action_result
            }
        }

        logger.info(f"✅ Processing complete")
        record_action(incident, diagnostic, action_result, "SUCCESS")
        return _response("SUCCESS", result)

    except Exception as e:
        logger.error(f"❌ Fatal error: {str(e)}")
        logger.error(traceback.format_exc())
        record_action(incident or {}, diagnostic, action_result, "ERROR")
        return _response("ERROR", {"error": str(e)})


def _response(status: str, body, incident: dict | None = None) -> dict:
    """Formatage standard de la réponse Lambda"""
    payload = {"status": status}
    if incident:
        payload["incident_summary"] = {
            "alarm": incident.get("alarm_name"),
            "action_type": incident.get("action_type"),
            "resource": incident.get("resource_id")
        }
    payload.update(body if isinstance(body, dict) else {"message": body})
    return {"statusCode": 200, "body": json.dumps(payload, default=str)}