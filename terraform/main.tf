terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  # Décommente quand tu as un bucket S3 pour le state
  # backend "s3" {
  #   bucket = "aaah-terraform-state"
  #   key    = "poc/terraform.tfstate"
  #   region = "eu-west-1"
  # }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = "AAAH"
      Environment = var.environment
      ManagedBy   = "Terraform"
      Owner       = "Smartovate"
    }
  }
}

# ─────────────────────────────────────────
# MODULE VPC
# ─────────────────────────────────────────
module "vpc" {
  source = "./modules/vpc"

  project_name       = var.project_name
  environment        = var.environment
  vpc_cidr           = var.vpc_cidr
  availability_zones = var.availability_zones
  public_subnets     = var.public_subnets
  private_subnets    = var.private_subnets
}

# ─────────────────────────────────────────
# MODULE IAM
# ─────────────────────────────────────────
module "iam" {
  source = "./modules/iam"

  project_name = var.project_name
  environment  = var.environment
  aws_region   = var.aws_region
  account_id   = data.aws_caller_identity.current.account_id
}

# ─────────────────────────────────────────
# MODULE EC2 (Launch Template)
# ─────────────────────────────────────────
module "ec2" {
  source = "./modules/ec2"

  project_name              = var.project_name
  environment               = var.environment
  aws_region                = var.aws_region
  instance_type             = var.ec2_instance_type
  ec2_security_group_id     = module.vpc.ec2_security_group_id
  ec2_instance_profile_name = module.iam.ec2_instance_profile_name
}

# ─────────────────────────────────────────
# MODULE ASG (Auto Scaling Group + ALB)
# ─────────────────────────────────────────
module "asg" {
  source = "./modules/asg"

  project_name            = var.project_name
  environment             = var.environment
  vpc_id                  = module.vpc.vpc_id
  public_subnet_ids       = module.vpc.public_subnet_ids
  launch_template_id      = module.ec2.launch_template_id
  launch_template_version = module.ec2.launch_template_latest_version
  min_size                = var.asg_min_size
  max_size                = var.asg_max_size
  desired_capacity        = var.asg_desired_capacity
}



# ============================================
# Module SNS
# ============================================
module "sns" {
  source = "./modules/sns"

  project_name = var.project_name
  alert_email  = var.alert_email
}

# ============================================
# Module CloudWatch
# ============================================
module "cloudwatch" {
  source = "./modules/cloudwatch"

  project_name            = var.project_name
  sns_topic_arn           = module.sns.topic_arn
  asg_name                = module.asg.asg_name
  alb_arn_suffix          = module.asg.alb_arn_suffix
  target_group_arn_suffix = module.asg.target_group_arn_suffix
}


# ============================================
# Module DynamoDB (Cooldown Lock)
# ============================================
module "dynamodb" {
  source        = "./modules/dynamodb"
  project_name  = var.project_name
  environment   = var.environment
  sns_topic_arn = module.sns.topic_arn
}

# ============================================
# Module SSM (Runbooks Automation)
# ============================================
module "ssm" {
  source              = "./modules/ssm"
  project_name        = var.project_name
  environment         = var.environment
  automation_role_arn = module.iam.ssm_automation_role_arn
  initial_lt_version  = module.ec2.launch_template_latest_version
}

# ============================================
# Module Lambda (Agent IA)
# ============================================
module "lambda" {
  source                         = "./modules/lambda"
  project_name                   = var.project_name
  environment                    = var.environment
  aws_region                     = var.aws_region
  agent_source_dir               = "${path.module}/../agent"
  lambda_role_arn                = module.iam.lambda_role_arn
  sns_topic_arn                  = module.sns.topic_arn
  asg_name                       = module.asg.asg_name
  alb_arn_suffix                 = module.asg.alb_arn_suffix
  tg_arn_suffix                  = module.asg.target_group_arn_suffix
  dynamodb_table_name            = module.dynamodb.table_name
  bedrock_model_id               = "anthropic.claude-3-sonnet-20240229-v1:0"
  ssm_restart_document           = module.ssm.restart_service_document_name
  ssm_cpu_diagnostic_document    = module.ssm.cpu_diagnostic_document_name
  ssm_error_diagnostic_document  = module.ssm.error_diagnostic_document_name
  ssm_last_good_lt_version_param = module.ssm.last_good_lt_version_parameter_name
}

# ============================================
# Module Dashboard (Dashboard opérateur)
# ============================================
module "dashboard" {
  source                     = "./modules/dashboard"
  project_name               = var.project_name
  environment                = var.environment
  aws_region                 = var.aws_region
  account_id                 = data.aws_caller_identity.current.account_id
  dashboard_api_source_dir   = "${path.module}/../agent/dashboard_api"
  dashboard_html_template    = "${path.module}/../agent/dashboard_api/dashboard.html.tpl"
  dashboard_api_role_arn     = module.iam.dashboard_api_role_arn
  actions_history_table_name = module.dynamodb.actions_history_table_name
}
# ─────────────────────────────────────────
# DATA SOURCES
# ─────────────────────────────────────────
data "aws_caller_identity" "current" {}
data "aws_region" "current" {}
