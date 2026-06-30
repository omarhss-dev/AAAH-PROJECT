# AAAH — AWS AIOps Autonomous Healer
**PoC SMARTOVATE LTD · Juin–Juillet 2026**

Agent DevOps autonome pour infrastructure auto-réparatrice sur AWS.

---

## Stack technique
- **IaC** : Terraform 1.6+
- **Agent IA** : Python 3.11 · LangChain · Boto3
- **LLM** : AWS Bedrock (Claude 3 Sonnet)
- **Monitoring** : CloudWatch · CloudTrail
- **Remédiation** : SSM Run Command · Auto Scaling API
- **Notification** : Slack Webhook · Jira API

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

## Cas d'usage implémentés

- [ ] **CPU High** → Scale Out Auto Scaling Group
- [ ] **Service Down** → Restart via SSM
- [ ] **High Error Rate** → Rollback déploiement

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
│       └── sns/
├── agent/
│   ├── core/
│   ├── remediation/
│   └── notification/
└── docs/
```
