# ============================================
# Module CloudWatch — AAAH
# 3 alarmes = 3 cas d'usage du cahier des charges
# ============================================

# --------------------------------------------
# Alarme 1 : CPU High → Cas Scale Out
# --------------------------------------------
resource "aws_cloudwatch_metric_alarm" "cpu_high" {
  alarm_name          = "${var.project_name}-cpu-high"
  alarm_description   = "CPU > 80% pendant 5 min — declenche Scale Out"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 5          # 5 periodes de 60s = 5 minutes
  threshold           = 80
  treat_missing_data  = "notBreaching"

  metric_query {
    id          = "cpu"
    return_data = true

    metric {
      metric_name = "CPUUtilization"
      namespace   = "AWS/EC2"
      period      = 60
      stat        = "Average"

      dimensions = {
        AutoScalingGroupName = var.asg_name
      }
    }
  }

  alarm_actions = [var.sns_topic_arn]
  ok_actions    = [var.sns_topic_arn]

  tags = {
    Name    = "${var.project_name}-cpu-high"
    Project = var.project_name
    UseCase = "scale-out"
  }
}

# --------------------------------------------
# Alarme 2 : Service Down → Cas Restart SSM
# --------------------------------------------
resource "aws_cloudwatch_metric_alarm" "service_down" {
  alarm_name          = "${var.project_name}-service-down"
  alarm_description   = "UnHealthyHostCount >= 1 pendant 2 min — declenche Restart SSM"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 2          # 2 periodes de 60s = 2 minutes
  threshold           = 1
  treat_missing_data  = "notBreaching"

  metric_query {
    id          = "unhealthy"
    return_data = true

    metric {
      metric_name = "UnHealthyHostCount"
      namespace   = "AWS/ApplicationELB"
      period      = 60
      stat        = "Average"

      dimensions = {
        LoadBalancer = var.alb_arn_suffix
        TargetGroup  = var.target_group_arn_suffix
      }
    }
  }

  alarm_actions = [var.sns_topic_arn]
  ok_actions    = [var.sns_topic_arn]

  tags = {
    Name    = "${var.project_name}-service-down"
    Project = var.project_name
    UseCase = "restart-ssm"
  }
}

# --------------------------------------------
# Alarme 3 : High Error Rate → Cas Rollback
# Metric Math : (5xx / total requests) * 100
# --------------------------------------------
resource "aws_cloudwatch_metric_alarm" "high_error_rate" {
  alarm_name          = "${var.project_name}-high-error-rate"
  alarm_description   = "Taux d'erreur 5xx > 5% — declenche Rollback"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2          # 2 periodes de 60s = 2 minutes
  threshold           = 5
  treat_missing_data  = "notBreaching"

  # Metric 1 : compteur de 5xx
  metric_query {
    id          = "errors"
    return_data = false

    metric {
      metric_name = "HTTPCode_Target_5XX_Count"
      namespace   = "AWS/ApplicationELB"
      period      = 60
      stat        = "Sum"

      dimensions = {
        LoadBalancer = var.alb_arn_suffix
      }
    }
  }

  # Metric 2 : total des requetes
  metric_query {
    id          = "requests"
    return_data = false

    metric {
      metric_name = "RequestCount"
      namespace   = "AWS/ApplicationELB"
      period      = 60
      stat        = "Sum"

      dimensions = {
        LoadBalancer = var.alb_arn_suffix
      }
    }
  }

  # Metric Math : taux d'erreur en pourcentage
  # IF(requests > 0, errors/requests * 100, 0) evite division par zero
  metric_query {
    id          = "error_rate"
    expression  = "IF(requests > 0, (errors / requests) * 100, 0)"
    label       = "Error Rate (%)"
    return_data = true
  }

  alarm_actions = [var.sns_topic_arn]
  ok_actions    = [var.sns_topic_arn]

  tags = {
    Name    = "${var.project_name}-high-error-rate"
    Project = var.project_name
    UseCase = "rollback"
  }
}
