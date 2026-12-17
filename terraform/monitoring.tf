resource "aws_sns_topic" "alerts" {
  name = "${local.p}-alerts"
}

resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

resource "aws_cloudwatch_log_group" "g" {
  for_each          = toset(["app", "db"])
  name              = "/${local.p}/${each.key}"
  retention_in_days = 7
}

resource "aws_cloudwatch_metric_alarm" "cpu" {
  for_each            = local.vms
  alarm_name          = "${local.p}-cpu-${each.key}"
  namespace           = "AWS/EC2"
  metric_name         = "CPUUtilization"
  dimensions          = { InstanceId = aws_instance.vm[each.key].id }
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 1
  threshold           = 80
  comparison_operator = "GreaterThanThreshold"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  ok_actions          = [aws_sns_topic.alerts.arn]
}

resource "aws_cloudwatch_metric_alarm" "errors" {
  alarm_name          = "${local.p}-5xx-per-min"
  threshold           = 20
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  ok_actions          = [aws_sns_topic.alerts.arn]

  metric_query {
    id          = "total"
    expression  = "FILL(t,0)+FILL(e,0)"
    return_data = true
  }
  dynamic "metric_query" {
    for_each = { t = "HTTPCode_Target_5XX_Count", e = "HTTPCode_ELB_5XX_Count" }
    content {
      id = metric_query.key
      metric {
        namespace   = "AWS/ApplicationELB"
        metric_name = metric_query.value
        dimensions  = { LoadBalancer = aws_lb.app.arn_suffix }
        period      = 60
        stat        = "Sum"
      }
    }
  }
}

resource "aws_cloudwatch_metric_alarm" "unhealthy" {
  alarm_name          = "${local.p}-unhealthy-targets"
  namespace           = "AWS/ApplicationELB"
  metric_name         = "UnHealthyHostCount"
  dimensions          = { LoadBalancer = aws_lb.app.arn_suffix, TargetGroup = aws_lb_target_group.app.arn_suffix }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  ok_actions          = [aws_sns_topic.alerts.arn]
}

resource "aws_cloudwatch_metric_alarm" "lag" {
  alarm_name          = "${local.p}-replication-lag"
  namespace           = local.p
  metric_name         = "ReplicationLag"
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 3
  threshold           = 300
  comparison_operator = "GreaterThanThreshold"
  alarm_actions       = [aws_sns_topic.alerts.arn]
}

locals {
  lb = ["LoadBalancer", aws_lb.app.arn_suffix]
  widgets = {
    "LB requests and 5xx" = [
      concat(["AWS/ApplicationELB", "RequestCount"], local.lb, [{ stat = "Sum" }]),
      concat(["AWS/ApplicationELB", "HTTPCode_Target_5XX_Count"], local.lb, [{ stat = "Sum" }]),
    ]
    "LB latency p95"   = [concat(["AWS/ApplicationELB", "TargetResponseTime"], local.lb, [{ stat = "p95" }])]
    "Node CPU"         = [for k, v in aws_instance.vm : ["AWS/EC2", "CPUUtilization", "InstanceId", v.id, { label = k }]]
    "Node memory %"    = [for k, v in local.vms : [local.p, "MemoryUsed", "Node", k]]
    "HPA and restarts" = [[local.p, "HpaReplicas"], [local.p, "PodRestarts"]]
    "Database"         = [[local.p, "ReplicationLag"], [local.p, "DbConnections"], [local.p, "DbDiskUsed"]]
  }
}

resource "aws_cloudwatch_dashboard" "main" {
  dashboard_name = local.p
  dashboard_body = jsonencode({
    widgets = concat(
      [for title, m in local.widgets : {
        type       = "metric", width = 8, height = 6
        properties = { title = title, region = "us-east-1", metrics = m, period = 60 }
      }],
      [{
        type = "log", width = 24, height = 6
        properties = {
          title = "App rate, errors, duration", region = "us-east-1"
          query = "SOURCE '/${local.p}/app' | filter msg='request' | stats count(*) as rate, sum(status>=500) as errors, pct(duration_ms,95) as p95 by bin(1m)"
          view  = "timeSeries"
        }
      }]
    )
  })
}
