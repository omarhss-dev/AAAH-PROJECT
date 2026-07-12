"""
Historique des actions de l'agent — alimente le dashboard opérateur.
Écriture best-effort : ne doit jamais faire échouer le flux principal
de remédiation (même pattern que SlackNotifier).
"""
import json
import time
import uuid
import logging
from decimal import Decimal
from datetime import datetime, timezone
import boto3
from botocore.exceptions import ClientError
from agent.config import AWS_REGION, ACTIONS_HISTORY_TABLE_NAME

logger = logging.getLogger(__name__)

TTL_SECONDS = 30 * 24 * 3600  # 30 jours

_table = None


def _get_table():
    global _table
    if _table is None:
        _table = boto3.resource("dynamodb", region_name=AWS_REGION).Table(
            ACTIONS_HISTORY_TABLE_NAME
        )
    return _table


def record_action(
    incident: dict,
    diagnostic: dict | None,
    action_result: dict | None,
    status: str
) -> None:
    """
    Enregistre une action de l'agent (incident + diagnostic + remédiation)
    pour affichage sur le dashboard opérateur.

    Args:
        incident: incident parsé depuis SNS
        diagnostic: diagnostic Bedrock (peut être None si non atteint)
        action_result: résultat de la remédiation (peut être None)
        status: SUCCESS | SKIPPED | ERROR
    """
    now = datetime.now(timezone.utc)
    item = {
        "pk": "ACTION",
        "sk": f"{now.isoformat()}#{uuid.uuid4().hex[:8]}",
        "timestamp": now.isoformat(),
        "status": status,
        "alarm_name": incident.get("alarm_name"),
        "resource_id": incident.get("resource_id"),
        "expires_at": int(time.time()) + TTL_SECONDS,
    }

    if diagnostic:
        item["root_cause_category"] = diagnostic.get("root_cause_category")
        item["recommended_action"] = diagnostic.get("recommended_action")
        item["reasoning"] = diagnostic.get("reasoning")
        confidence = diagnostic.get("confidence")
        if confidence is not None:
            item["confidence"] = Decimal(str(confidence))

    if action_result:
        item["action_success"] = bool(action_result.get("success"))
        item["action_details"] = json.dumps(action_result, default=str)

    item = {k: v for k, v in item.items() if v is not None}

    try:
        _get_table().put_item(Item=item)
    except ClientError as e:
        logger.warning(f"Failed to record action history (non-blocking): {e}")
    except Exception as e:
        logger.warning(f"Unexpected error recording action history (non-blocking): {e}")
