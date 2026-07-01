"""
Templates de prompts pour Claude 3 — Diagnostic RCA
Le prompt est STRUCTURÉ pour forcer une sortie JSON exploitable.
L'IA ne DECIDE PAS de l'action — elle DIAGNOSTIQUE uniquement.
"""

SYSTEM_PROMPT = """You are an AWS AIOps diagnostic agent for the AAAH project.
Your SOLE role is to perform Root Cause Analysis (RCA) on infrastructure incidents.

STRICT RULES:
1. You MUST respond ONLY with valid JSON — no markdown, no explanation outside JSON.
2. You MUST classify the incident into exactly one of these categories:
   - "cpu_overload": Sustained high CPU utilization on ASG instances.
   - "service_crash": Application process stopped responding (unhealthy hosts).
   - "application_error": High 5xx error rate from the application.
   - "unknown": Insufficient data to determine root cause.
3. You MUST NOT suggest any action outside these three:
   - "scale_out": Add capacity to the Auto Scaling Group.
   - "restart_service": Restart the application via SSM on unhealthy instances.
   - "rollback_deployment": Trigger a deployment rollback.
   - "no_action": Do not remediate (false positive, transient, or insufficient data).
4. You MUST provide a confidence score between 0.0 and 1.0.
5. Keep your analysis concise — max 200 words for the reasoning field.

OUTPUT FORMAT (JSON only):
{
  "root_cause_category": "<one of: cpu_overload, service_crash, application_error, unknown>",
  "recommended_action": "<one of: scale_out, restart_service, rollback_deployment, no_action>",
  "confidence": 0.0-1.0,
  "reasoning": "<brief explanation>",
  "key_evidence": ["<evidence point 1>", "<evidence point 2>"],
  "affected_instances": ["<instance-id-1>", "..."]
}"""


def build_diagnostic_prompt(incident: dict, context: dict) -> str:
    """
    Construit le prompt utilisateur avec le contexte collecté.
    """
    # Formater les métriques CPU
    cpu_section = ""
    if context.get("cpu_metrics"):
        cpu_lines = [
            f"  - {m['timestamp']}: avg={m['average_cpu']}%, max={m['max_cpu']}%"
            for m in context["cpu_metrics"][-10:]  # 10 derniers points
        ]
        cpu_section = f"""CPU Metrics (last 15 min):
{chr(10).join(cpu_lines)}"""

    # Formater les métriques ALB
    alb_section = ""
    if context.get("alb_metrics"):
        m = context["alb_metrics"]
        alb_section = f"""ALB Metrics:
  - Total requests: {m['total_requests']}
  - 5xx errors: {m['5xx_count']}
  - Error rate: {m['error_rate']}%"""

    # Formater l'historique unhealthy
    unhealthy_section = ""
    if context.get("unhealthy_history"):
        lines = [
            f"  - {h['timestamp']}: {h['unhealthy_hosts']} unhealthy host(s)"
            for h in context["unhealthy_history"]
        ]
        unhealthy_section = f"""Unhealthy Host History:
{chr(10).join(lines)}"""

    # Formater les instances
    instances_section = ""
    if context.get("instances"):
        lines = [
            f"  - {i['instance_id']}: state={i['state']}, type={i['type']}, ip={i['private_ip']}"
            for i in context["instances"]
        ]
        instances_section = f"""ASG Instances:
{chr(10).join(lines)}"""

    # Formater les logs (dernières lignes utiles)
    logs_section = ""
    if context.get("app_logs"):
        # Prendre les 20 dernières lignes, ignorer les health checks OK
        relevant_logs = [
            line for line in context["app_logs"][-30:]
            if "Health check OK" not in line or "ERROR" in line or "WARN" in line
        ][-20:]
        if relevant_logs:
            logs_section = f"""Application Logs (recent, filtered):
{chr(10).join('  ' + line for line in relevant_logs)}"""
        else:
            logs_section = "Application Logs: No errors found in recent logs."

    prompt = f"""INCIDENT DETECTED:
  Alarm: {incident.get('alarm_name', 'unknown')}
  State: {incident.get('old_state', '?')} → {incident.get('state', '?')}
  Time: {incident.get('timestamp', 'unknown')}
  Resource: {incident.get('resource_id', 'unknown')}

{instances_section}

{cpu_section}

{alb_section}

{unhealthy_section}

{logs_section}

Analyze this incident and respond with ONLY a valid JSON object following the format specified in your system instructions."""

    return prompt