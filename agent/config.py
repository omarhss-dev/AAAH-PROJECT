"""
Configuration centralisée de l'Agent AAAH
"""
import os

# AWS
AWS_REGION = os.getenv("AWS_REGION", "eu-west-1")
PROJECT_NAME = os.getenv("PROJECT_NAME", "aaah")
ENVIRONMENT = os.getenv("ENVIRONMENT", "poc")
ASG_NAME = os.getenv("ASG_NAME", "aaah-poc-asg")


ALARM_TO_ACTION = {
    f"{PROJECT_NAME}-cpu-high": "scale-out",
    f"{PROJECT_NAME}-service-down": "restart-ssm",
    f"{PROJECT_NAME}-high-error-rate": "rollback",
}

# DynamoDB
DYNAMODB_TABLE_NAME = f"{PROJECT_NAME}-{ENVIRONMENT}-cooldown-locks"

# SSM Automation — Runbooks (voir terraform/modules/ssm)
SSM_RESTART_DOCUMENT = os.getenv(
    "SSM_RESTART_DOCUMENT", f"{PROJECT_NAME}-{ENVIRONMENT}-restart-service"
)
SSM_CPU_DIAGNOSTIC_DOCUMENT = os.getenv(
    "SSM_CPU_DIAGNOSTIC_DOCUMENT", f"{PROJECT_NAME}-{ENVIRONMENT}-cpu-diagnostic"
)
SSM_ERROR_DIAGNOSTIC_DOCUMENT = os.getenv(
    "SSM_ERROR_DIAGNOSTIC_DOCUMENT", f"{PROJECT_NAME}-{ENVIRONMENT}-error-diagnostic"
)

# Référence de rollback — dernière version de Launch Template validée saine
# (mise à jour manuellement/CI via `aws ssm put-parameter --overwrite`)
SSM_LAST_GOOD_LT_VERSION_PARAM = os.getenv(
    "SSM_LAST_GOOD_LT_VERSION_PARAM", f"/aaah/{ENVIRONMENT}/last_good_lt_version"
)

# DynamoDB — Historique des actions (pour le dashboard opérateur)
ACTIONS_HISTORY_TABLE_NAME = os.getenv(
    "ACTIONS_HISTORY_TABLE_NAME", f"{PROJECT_NAME}-{ENVIRONMENT}-actions-history"
)

# Cooldown durations en secondes
COOLDOWN_DURATIONS = {
    "scale-out": 600,      # 10 minutes après un scale out
    "restart-ssm": 300,    # 5 minutes après un restart
    "rollback": 900,       # 15 minutes après un rollback
}

# Bedrock
BEDROCK_MODEL_ID = os.getenv(
    "BEDROCK_MODEL_ID", 
    "anthropic.claude-3-sonnet-20240229-v1:0"
)
BEDROCK_MAX_TOKENS = int(os.getenv("BEDROCK_MAX_TOKENS", "2000"))


# Whitelist stricte des actions autorisées
ALLOWED_ACTIONS = [
    "scale_out",
    "restart_service", 
    "rollback_deployment",
    "no_action",  # L'IA peut décider de ne rien faire
]
