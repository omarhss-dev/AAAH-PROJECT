"""
Exécution de runbooks SSM Automation — helper partagé.
Démarre un document Automation et attend sa complétion, en récupérant
le détail par étape (utile pour le diagnostic post-incident).
"""
import time
import logging
from botocore.exceptions import ClientError

logger = logging.getLogger(__name__)

TERMINAL_STATUSES = {"Success", "Failed", "TimedOut", "Cancelled"}


def start_and_wait(
    ssm_client,
    document_name: str,
    parameters: dict,
    timeout: int = 300,
    poll_interval: int = 5,
) -> dict:
    """
    Démarre une exécution SSM Automation et attend son statut terminal.

    Args:
        ssm_client: client boto3 "ssm"
        document_name: nom du document Automation (runbook)
        parameters: paramètres du runbook, ex: {"InstanceIds": [...]}
        timeout: durée max d'attente en secondes
        poll_interval: intervalle de polling en secondes

    Returns:
        dict: {success, execution_id, status, steps, error?}
    """
    logger.info(f"🔧 Starting SSM Automation runbook '{document_name}'")

    try:
        response = ssm_client.start_automation_execution(
            DocumentName=document_name,
            Parameters=parameters
        )
        execution_id = response["AutomationExecutionId"]
        logger.info(f"SSM Automation execution started: {execution_id}")

    except ClientError as e:
        logger.error(f"Failed to start automation '{document_name}': {e}")
        return {
            "success": False,
            "execution_id": None,
            "status": "StartFailed",
            "error": str(e),
            "steps": []
        }

    start_time = time.time()

    while time.time() - start_time < timeout:
        try:
            response = ssm_client.get_automation_execution(
                AutomationExecutionId=execution_id
            )
            execution = response["AutomationExecution"]
            status = execution["AutomationExecutionStatus"]

            if status in TERMINAL_STATUSES:
                steps = [
                    {
                        "name": step.get("StepName"),
                        "status": step.get("StepStatus"),
                        "outputs": step.get("Outputs", {})
                    }
                    for step in execution.get("StepExecutions", [])
                ]

                success = status == "Success"
                if not success:
                    logger.error(
                        f"❌ Automation '{document_name}' ended with status {status}: "
                        f"{execution.get('FailureMessage', '')}"
                    )
                else:
                    logger.info(f"✅ Automation '{document_name}' completed successfully")

                return {
                    "success": success,
                    "execution_id": execution_id,
                    "status": status,
                    "steps": steps
                }

            time.sleep(poll_interval)

        except ClientError as e:
            logger.error(f"Error polling automation execution {execution_id}: {e}")
            return {
                "success": False,
                "execution_id": execution_id,
                "status": "PollError",
                "error": str(e),
                "steps": []
            }

    logger.error(f"Timeout waiting for automation execution {execution_id}")
    return {
        "success": False,
        "execution_id": execution_id,
        "status": "TimedOut",
        "error": "Timeout waiting for automation completion",
        "steps": []
    }
