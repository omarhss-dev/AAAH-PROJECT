"""
Orchestrateur d'actions de remédiation.
Appelle le bon module selon le type d'action recommandé par l'IA.
"""
import logging
from agent.remediation.scale_out import ScaleOutRemediation
from agent.remediation.restart_service import RestartServiceRemediation
from agent.remediation.rollback import RollbackRemediation
from agent.config import ASG_NAME

logger = logging.getLogger(__name__)


class ActionExecutor:
    """
    Exécuteur d'actions avec whitelist stricte.
    L'IA recommande, cet exécuteur valide et exécute.
    """
    
    # Mapping action → module de remédiation
    ACTION_HANDLERS = {
        "scale_out": "execute_scale_out",
        "restart_service": "execute_restart",
        "rollback_deployment": "execute_rollback",
    }

    def __init__(self):
        self.scale_out = ScaleOutRemediation()
        self.restart = RestartServiceRemediation()
        self.rollback = RollbackRemediation()

    def execute(
        self,
        action_type: str,
        incident: dict,
        diagnostic: dict,
        context: dict
    ) -> dict:
        """
        Exécute l'action de remédiation après validation.
        
        Args:
            action_type: Type d'action (doit être dans ACTION_HANDLERS)
            incident: Détails de l'incident
            diagnostic: Diagnostic de l'IA
            context: Contexte collecté
            
        Returns:
            dict: Résultat de l'exécution
        """
        logger.info(f"⚡ Executing action: {action_type}")

        # Validation: l'action doit être dans la whitelist
        handler_name = self.ACTION_HANDLERS.get(action_type)
        if not handler_name:
            logger.warning(f"🚫 Unknown action type: {action_type}")
            return {
                "success": False,
                "action": action_type,
                "error": f"Action '{action_type}' not in whitelist"
            }

        # Appeler le handler correspondant
        handler = getattr(self, handler_name)
        return handler(incident, diagnostic, context)

    def execute_scale_out(
        self,
        incident: dict,
        diagnostic: dict,
        context: dict
    ) -> dict:
        """Exécute un scale out de l'ASG."""
        asg_name = incident.get("resource_id", ASG_NAME)
        
        # Extraire le nombre d'instances à ajouter (défaut: 1)
        scale_by = 1
        
        return self.scale_out.execute(asg_name, scale_by)

    def execute_restart(
        self,
        incident: dict,
        diagnostic: dict,
        context: dict
    ) -> dict:
        """Redémarre le service via SSM."""
        asg_name = incident.get("resource_id", ASG_NAME)
        
        return self.restart.execute(asg_name)

    def execute_rollback(
        self,
        incident: dict,
        diagnostic: dict,
        context: dict
    ) -> dict:
        """Capture les erreurs et applique une mitigation via runbook SSM."""
        # Extraire les métriques d'erreur du contexte
        alb_metrics = context.get("alb_metrics", {})
        error_rate = alb_metrics.get("error_rate", 0.0)
        error_count = alb_metrics.get("5xx_count", 0)

        asg_name = incident.get("resource_id", ASG_NAME)

        # L'ALB ARN suffix n'est pas dans l'incident, on le passe vide
        alb_arn_suffix = ""

        return self.rollback.execute(asg_name, alb_arn_suffix, error_rate, error_count)