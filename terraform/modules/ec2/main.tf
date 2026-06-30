# ═══════════════════════════════════════════════════════
# MODULE EC2 — AAAH Project
# Crée un Launch Template réutilisé par l'Auto Scaling Group.
# On ne crée PAS d'instance EC2 "standalone" ici : tout passe
# par l'ASG (module suivant) pour rester cohérent avec le
# cas d'usage "CPU High → Scale Out".
# ═══════════════════════════════════════════════════════

locals {
  name_prefix = "${var.project_name}-${var.environment}"
}

# ─────────────────────────────────────────
# AMI — Amazon Linux 2023 (dernière version, x86_64)
# ─────────────────────────────────────────
data "aws_ami" "amazon_linux_2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-*-x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# ─────────────────────────────────────────
# USER DATA — Bootstrap de l'instance
# Installe : CloudWatch Agent, SSM Agent (déjà présent sur AL2023),
# une fausse "app" web minimale pour simuler le service à surveiller
# ─────────────────────────────────────────
locals {
  user_data = base64encode(templatefile("${path.module}/user_data.sh.tpl", {
    project_name = var.project_name
    environment  = var.environment
    aws_region   = var.aws_region
  }))
}

# ─────────────────────────────────────────
# LAUNCH TEMPLATE
# ─────────────────────────────────────────
resource "aws_launch_template" "app" {
  name_prefix   = "${local.name_prefix}-lt-"
  image_id      = data.aws_ami.amazon_linux_2023.id
  instance_type = var.instance_type
  key_name      = var.key_name != "" ? var.key_name : null

  vpc_security_group_ids = [var.ec2_security_group_id]

  iam_instance_profile {
    name = var.ec2_instance_profile_name
  }

  # Métadonnées IMDSv2 obligatoire (bonne pratique sécurité)
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  monitoring {
    enabled = true  # Active les métriques CloudWatch détaillées (1 min)
  }

  user_data = local.user_data

  tag_specifications {
    resource_type = "instance"

    tags = {
      Name    = "${local.name_prefix}-app-instance"
      Project = var.project_name
    }
  }

  tag_specifications {
    resource_type = "volume"

    tags = {
      Name = "${local.name_prefix}-app-volume"
    }
  }

  tags = {
    Name = "${local.name_prefix}-launch-template"
  }
}
