# ═══════════════════════════════════════════════════════
# MODULE SSM — Runbooks Automation AAAH
# 3 documents SSM Automation = 3 cas d'usage du cahier des charges
# Remplacent les commandes shell brutes envoyées depuis l'agent Python
# par des runbooks versionnés, auditables et rejouables manuellement
# par un SRE (aws ssm start-automation-execution --document-name ...).
# ═══════════════════════════════════════════════════════

locals {
  name_prefix = "${var.project_name}-${var.environment}"
}

# --------------------------------------------
# Runbook 1 : Restart Service (cas Service Down)
# Diagnostic -> Restart -> Vérification santé applicative
# --------------------------------------------
resource "aws_ssm_document" "restart_service" {
  name            = "${local.name_prefix}-restart-service"
  document_type   = "Automation"
  document_format = "JSON"

  content = jsonencode({
    schemaVersion = "0.3"
    description   = "AAAH Runbook — Redémarre le service applicatif et vérifie sa santé (cas Service Down)."
    assumeRole    = "{{AutomationAssumeRole}}"

    parameters = {
      InstanceIds = {
        type        = "StringList"
        description = "Instances EC2 cibles"
      }
      AutomationAssumeRole = {
        type        = "String"
        description = "Rôle IAM assumé par SSM pour exécuter ce runbook"
        default     = var.automation_role_arn
      }
    }

    mainSteps = [
      {
        name      = "CaptureDiagnostics"
        action    = "aws:runCommand"
        onFailure = "Continue"
        inputs = {
          DocumentName = "AWS-RunShellScript"
          InstanceIds  = "{{InstanceIds}}"
          Parameters = {
            commands = [
              "echo '--- systemctl status aaah-app ---'",
              "systemctl status aaah-app --no-pager || true",
              "echo '--- last 50 lines of app.log ---'",
              "tail -n 50 /var/log/aaah-app/app.log || true"
            ]
          }
        }
      },
      {
        name   = "RestartService"
        action = "aws:runCommand"
        inputs = {
          DocumentName = "AWS-RunShellScript"
          InstanceIds  = "{{InstanceIds}}"
          Parameters = {
            commands = [
              "systemctl restart aaah-app"
            ]
          }
        }
      },
      {
        name   = "VerifyHealth"
        action = "aws:runCommand"
        inputs = {
          DocumentName = "AWS-RunShellScript"
          InstanceIds  = "{{InstanceIds}}"
          Parameters = {
            commands = [
              "for i in 1 2 3 4 5; do",
              "  if curl -sf http://localhost:8000/health; then echo 'HEALTHY'; exit 0; fi",
              "  sleep 3",
              "done",
              "echo 'UNHEALTHY after retries' >&2",
              "exit 1"
            ]
          }
        }
      }
    ]
  })

  tags = {
    Name    = "${local.name_prefix}-restart-service-runbook"
    Project = var.project_name
    UseCase = "restart-ssm"
  }
}

# --------------------------------------------
# Runbook 2 : CPU Diagnostic (cas CPU High)
# Capture non-bloquante de contexte RCA, en parallèle du scale-out ASG
# --------------------------------------------
resource "aws_ssm_document" "cpu_diagnostic" {
  name            = "${local.name_prefix}-cpu-diagnostic"
  document_type   = "Automation"
  document_format = "JSON"

  content = jsonencode({
    schemaVersion = "0.3"
    description   = "AAAH Runbook — Capture les processus consommateurs de CPU pour le RCA (cas CPU High)."
    assumeRole    = "{{AutomationAssumeRole}}"

    parameters = {
      InstanceIds = {
        type        = "StringList"
        description = "Instances EC2 cibles"
      }
      AutomationAssumeRole = {
        type        = "String"
        description = "Rôle IAM assumé par SSM pour exécuter ce runbook"
        default     = var.automation_role_arn
      }
    }

    mainSteps = [
      {
        name      = "CaptureTopProcesses"
        action    = "aws:runCommand"
        onFailure = "Continue"
        inputs = {
          DocumentName = "AWS-RunShellScript"
          InstanceIds  = "{{InstanceIds}}"
          Parameters = {
            commands = [
              "echo '--- uptime ---'",
              "uptime",
              "echo '--- top 20 processus par CPU ---'",
              "ps aux --sort=-%cpu | head -20"
            ]
          }
        }
      }
    ]
  })

  tags = {
    Name    = "${local.name_prefix}-cpu-diagnostic-runbook"
    Project = var.project_name
    UseCase = "scale-out"
  }
}

# --------------------------------------------
# Runbook 3 : Error Diagnostic + Mitigation (cas High Error Rate)
# Capture des erreurs applicatives puis mitigation immédiate (restart).
# Le rollback de déploiement complet (CodeDeploy/ECS/EKS) reste hors
# scope PoC — voir agent/remediation/rollback.py.
# --------------------------------------------
resource "aws_ssm_document" "error_diagnostic" {
  name            = "${local.name_prefix}-error-diagnostic"
  document_type   = "Automation"
  document_format = "JSON"

  content = jsonencode({
    schemaVersion = "0.3"
    description   = "AAAH Runbook — Capture les erreurs applicatives puis applique une mitigation immédiate (cas High Error Rate)."
    assumeRole    = "{{AutomationAssumeRole}}"

    parameters = {
      InstanceIds = {
        type        = "StringList"
        description = "Instances EC2 cibles"
      }
      AutomationAssumeRole = {
        type        = "String"
        description = "Rôle IAM assumé par SSM pour exécuter ce runbook"
        default     = var.automation_role_arn
      }
    }

    mainSteps = [
      {
        name      = "CaptureErrorLogs"
        action    = "aws:runCommand"
        onFailure = "Continue"
        inputs = {
          DocumentName = "AWS-RunShellScript"
          InstanceIds  = "{{InstanceIds}}"
          Parameters = {
            commands = [
              "echo '--- erreurs dans les 100 dernieres lignes de app.log ---'",
              "tail -n 100 /var/log/aaah-app/app.log | grep -i error || echo 'Aucune ligne ERROR trouvee'"
            ]
          }
        }
      },
      {
        name   = "MitigateService"
        action = "aws:runCommand"
        inputs = {
          DocumentName = "AWS-RunShellScript"
          InstanceIds  = "{{InstanceIds}}"
          Parameters = {
            commands = [
              "systemctl restart aaah-app"
            ]
          }
        }
      }
    ]
  })

  tags = {
    Name    = "${local.name_prefix}-error-diagnostic-runbook"
    Project = var.project_name
    UseCase = "rollback"
  }
}

# --------------------------------------------
# Paramètre "last known good" — référence de rollback
# Mis à jour manuellement/par CI après validation d'un déploiement sain :
#   aws ssm put-parameter --name <ce nom> --value <version> --type String --overwrite
# `ignore_changes` évite qu'un futur `terraform apply` n'écrase la valeur
# mise à jour opérationnellement.
# --------------------------------------------
resource "aws_ssm_parameter" "last_good_lt_version" {
  name        = "/aaah/${var.environment}/last_good_lt_version"
  description = "Dernière version du Launch Template ASG validée comme saine — référence pour le rollback automatique"
  type        = "String"
  value       = var.initial_lt_version

  tags = {
    Name    = "${local.name_prefix}-last-good-lt-version"
    Project = var.project_name
  }

  lifecycle {
    ignore_changes = [value]
  }
}
