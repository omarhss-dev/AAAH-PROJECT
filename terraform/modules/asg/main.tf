# ═══════════════════════════════════════════════════════
# MODULE ASG — AAAH Project
# Crée :
#   - Application Load Balancer (health checks → détection Service Down)
#   - Target Group
#   - Auto Scaling Group (cible du Scale Out)
# ═══════════════════════════════════════════════════════

locals {
  name_prefix = "${var.project_name}-${var.environment}"
}

# ─────────────────────────────────────────
# SECURITY GROUP — ALB
# ─────────────────────────────────────────
resource "aws_security_group" "alb" {
  name        = "${local.name_prefix}-alb-sg"
  description = "Security group pour lApplication Load Balancer"
  vpc_id      = var.vpc_id

  ingress {
    description = "HTTP depuis internet"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${local.name_prefix}-alb-sg"
  }
}

# ─────────────────────────────────────────
# APPLICATION LOAD BALANCER
# ─────────────────────────────────────────
resource "aws_lb" "app" {
  name               = "${local.name_prefix}-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = var.public_subnet_ids

  enable_deletion_protection = false # OK pour un PoC, jamais en prod

  tags = {
    Name = "${local.name_prefix}-alb"
  }
}

# ─────────────────────────────────────────
# TARGET GROUP — health check /health
# C'est CE health check qui déclenche l'alarme
# "Service Down" (cas d'usage 2)
# ─────────────────────────────────────────
resource "aws_lb_target_group" "app" {
  name     = "${local.name_prefix}-tg"
  port     = 8000
  protocol = "HTTP"
  vpc_id   = var.vpc_id

  health_check {
    enabled             = true
    path                = "/health"
    protocol            = "HTTP"
    healthy_threshold   = 2
    unhealthy_threshold = 2 # 2 échecs consécutifs → unhealthy
    timeout             = 5
    interval            = 15 # vérifie toutes les 15s
    matcher             = "200"
  }

  deregistration_delay = 30 # accélère le PoC (défaut 300s)

  tags = {
    Name = "${local.name_prefix}-tg"
  }
}

resource "aws_lb_listener" "app" {
  load_balancer_arn = aws_lb.app.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app.arn
  }
}

# ─────────────────────────────────────────
# AUTO SCALING GROUP
# ─────────────────────────────────────────
resource "aws_autoscaling_group" "app" {
  name                      = "${local.name_prefix}-asg"
  vpc_zone_identifier       = var.public_subnet_ids
  target_group_arns         = [aws_lb_target_group.app.arn]
  health_check_type         = "ELB" # Utilise le health check ALB, pas juste EC2 status
  health_check_grace_period = 60

  min_size         = var.min_size
  max_size         = var.max_size
  desired_capacity = var.desired_capacity

  launch_template {
    id      = var.launch_template_id
    version = var.launch_template_version
  }

  # IMPORTANT pour l'agent : permet d'identifier
  # facilement les instances appartenant à cet ASG
  tag {
    key                 = "Name"
    value               = "${local.name_prefix}-asg-instance"
    propagate_at_launch = true
  }

  tag {
    key                 = "Project"
    value               = var.project_name
    propagate_at_launch = true # Requis pour les conditions IAM (ResourceTag)
  }

  # Politique de mise à jour : remplace les instances une à une
  instance_refresh {
    strategy = "Rolling"
    preferences {
      min_healthy_percentage = 50
    }
  }

  lifecycle {
    create_before_destroy = true
  }
}

# ─────────────────────────────────────────
# SCALING POLICIES
# Note : l'agent IA appelle directement
# SetDesiredCapacity via Boto3 (action ciblée),
# mais on garde une policy de scaling standard
# comme filet de sécurité / fallback natif AWS.
# ─────────────────────────────────────────
resource "aws_autoscaling_policy" "scale_out" {
  name                   = "${local.name_prefix}-scale-out"
  scaling_adjustment     = 1
  adjustment_type        = "ChangeInCapacity"
  cooldown               = 300
  autoscaling_group_name = aws_autoscaling_group.app.name
}

resource "aws_autoscaling_policy" "scale_in" {
  name                   = "${local.name_prefix}-scale-in"
  scaling_adjustment     = -1
  adjustment_type        = "ChangeInCapacity"
  cooldown               = 300
  autoscaling_group_name = aws_autoscaling_group.app.name
}
