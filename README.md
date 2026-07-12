# AAAH — AWS AIOps Autonomous Healer
**PoC SMARTOVATE LTD · Juin–Juillet 2026**

Agent DevOps autonome pour infrastructure auto-réparatrice sur AWS.

---

## Stack technique
- **IaC** : Terraform 1.6+
- **Agent IA** : Python 3.11 · LangChain · Boto3
- **LLM** : AWS Bedrock (Claude 3 Sonnet)
- **Monitoring** : CloudWatch · CloudTrail
- **Remédiation** : SSM Automation Runbooks · Auto Scaling API · Rollback ASG (Launch Template + Instance Refresh)
- **Notification** : Slack Webhook · Jira API
- **Observabilité** : Dashboard opérateur (S3 + API Gateway + Lambda + DynamoDB)

## Prérequis

```bash
terraform --version   # >= 1.6.0
aws --version         # >= 2.0
python --version      # >= 3.11
```

## Déploiement

```bash
# 1. Configurer AWS CLI
aws configure

# 2. Activer Bedrock (console AWS → Bedrock → Model access → Claude 3)

# 3. Déployer l'infrastructure
cd terraform
terraform init
terraform plan
terraform apply

# 4. Vérifier les outputs
terraform output
```

## Modules Terraform

| Module | Description | Statut |
|--------|-------------|--------|
| vpc | VPC, Subnets, IGW, NAT, SGs | ✅ |
| iam | Rôles Lambda + EC2, Policies | ✅ |
| ec2 | Instances + Auto Scaling Group | 🔄 Semaine 2 |
| rds | Base de données MySQL | 🔄 Semaine 2 |
| sns | Topic alertes AIOps | 🔄 Semaine 2 |
| cloudwatch | Alarmes CPU + Error Rate | 🔄 Semaine 2 |
| dynamodb | Table cooldown-locks | 🔄 Semaine 2 |
| lambda | Fonction orchestrateur | 🔄 Semaine 3 |
| ssm | Runbooks Automation (restart/diagnostic) + paramètre de rollback | ✅ |
| dashboard | Dashboard opérateur (S3 + API Gateway + Lambda) | ✅ |

## Cas d'usage implémentés

- [x] **CPU High** → Scale Out Auto Scaling Group + runbook SSM de diagnostic CPU (non-bloquant)
- [x] **Service Down** → Runbook SSM Automation `restart-service` (diagnostic → restart → vérification santé)
- [x] **High Error Rate** → Rollback ASG automatique si un déploiement récent est suspecté, sinon
  runbook SSM Automation `error-diagnostic` (capture erreurs → mitigation) — voir "Rollback
  automatique" ci-dessous — + log d'audit CloudWatch

Les 3 runbooks SSM sont aussi invocables manuellement par un SRE :
```bash
aws ssm start-automation-execution \
  --document-name <sortie terraform ssm_restart_service_runbook> \
  --parameters InstanceIds=i-0123456789abcdef0
```

## Rollback automatique

L'ASG a un Launch Template versionné et un `instance_refresh` Rolling déjà configurés
(pas de pipeline CodeDeploy/ECS/EKS dans ce PoC). Le rollback automatique repose sur ce
mécanisme natif : quand l'agent IA déclenche `rollback_deployment` (alarme `high-error-rate`),
il compare la version de Launch Template courante de l'ASG à un paramètre SSM Parameter Store
`last_good_lt_version`.

- Si les versions diffèrent (déploiement récent suspecté) → **rollback réel** : l'agent
  repointe l'ASG sur la version connue saine puis déclenche un `start_instance_refresh`
  (remplacement rolling des instances).
- Sinon → comportement de mitigation existant (capture des erreurs + restart via runbook SSM).

Ce paramètre n'est **pas** mis à jour automatiquement : après avoir déployé et validé une
nouvelle version du Launch Template comme saine, il faut la promouvoir explicitement
(typiquement en fin de pipeline de déploiement, après un temps d'observation) :

```bash
aws ssm put-parameter \
  --name <sortie terraform ssm_last_good_lt_version_parameter> \
  --value <nouvelle version du Launch Template> \
  --type String \
  --overwrite
```

## Dashboard opérateur

`terraform output dashboard_url` donne l'URL du dashboard (site statique S3) qui liste les
actions récentes de l'agent : incident, diagnostic IA (cause racine, confiance, raisonnement)
et remédiation effectuée (succès/échec, détails). Alimenté par la table DynamoDB
`actions-history`, servi via une API Gateway HTTP API + Lambda de lecture seule.

⚠️ **PoC uniquement** : l'API et le site S3 sont accessibles sans authentification (cohérent
avec l'ALB déjà public en HTTP). Avant toute mise en production, ajouter une authentification
(Cognito/IAM) et servir le site via CloudFront en HTTPS.

## Structure du projet

```
aaah-project/
├── terraform/
│   ├── main.tf
│   ├── variables.tf
│   ├── outputs.tf
│   ├── terraform.tfvars
│   └── modules/
│       ├── vpc/
│       ├── iam/
│       ├── ec2/
│       ├── asg/
│       ├── rds/
│       ├── cloudwatch/
│       ├── lambda/
│       ├── dynamodb/
│       ├── sns/
│       ├── ssm/
│       └── dashboard/
├── agent/
│   ├── ai/
│   ├── context/
│   ├── cooldown/
│   ├── remediation/
│   ├── notification/
│   ├── history/
│   └── dashboard_api/
└── docs/
```
