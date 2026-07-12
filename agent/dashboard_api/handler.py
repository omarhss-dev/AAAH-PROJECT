"""
Dashboard API — Lambda de lecture seule sur l'historique des actions AAAH.
Package séparé et minimal : pas de dépendance sur le reste de l'agent
(agent.remediation / agent.ai), pour garder ce déploiement léger.
"""
import os
import json
import logging
from decimal import Decimal
import boto3
from boto3.dynamodb.conditions import Key

logger = logging.getLogger(__name__)

TABLE_NAME = os.environ["ACTIONS_HISTORY_TABLE_NAME"]
AWS_REGION = os.environ.get("AWS_REGION", "eu-west-1")

dynamodb = boto3.resource("dynamodb", region_name=AWS_REGION)
table = dynamodb.Table(TABLE_NAME)

CORS_HEADERS = {
    "Content-Type": "application/json",
    "Access-Control-Allow-Origin": "*",
    "Access-Control-Allow-Methods": "GET,OPTIONS",
}


def _json_default(value):
    if isinstance(value, Decimal):
        return float(value)
    raise TypeError(f"Object of type {type(value)} is not JSON serializable")


def lambda_handler(event, context):
    """
    GET /actions?limit=50 — retourne les N dernières actions de l'agent
    (incident, diagnostic IA, remédiation), les plus récentes en premier.
    """
    query = event.get("queryStringParameters") or {}
    try:
        limit = min(int(query.get("limit", 50)), 200)
    except (TypeError, ValueError):
        limit = 50

    try:
        response = table.query(
            KeyConditionExpression=Key("pk").eq("ACTION"),
            ScanIndexForward=False,
            Limit=limit,
        )
        items = response.get("Items", [])
    except Exception as e:
        logger.error(f"Failed to query actions history: {e}")
        return {
            "statusCode": 500,
            "headers": CORS_HEADERS,
            "body": json.dumps({"error": "Failed to query actions history"}),
        }

    return {
        "statusCode": 200,
        "headers": CORS_HEADERS,
        "body": json.dumps(items, default=_json_default),
    }
