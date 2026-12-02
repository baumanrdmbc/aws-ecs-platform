resource "aws_sns_topic" "ops" { name = "${local.name}-ops" }
resource "aws_sns_topic_subscription" "ops" {
  topic_arn = aws_sns_topic.ops.arn
  protocol  = "email"
  endpoint  = var.alert_email
}
locals {
  metrics = {
    latency       = { name = "TargetResponseTime", stat = "Average", threshold = 1 }
    target_errors = { name = "HTTPCode_Target_5XX_Count", stat = "Sum", threshold = 1 }
    lb_errors     = { name = "HTTPCode_ELB_5XX_Count", stat = "Sum", threshold = 1 }
  }
}
resource "aws_cloudwatch_metric_alarm" "traffic" {
  for_each            = local.metrics
  alarm_name          = "${local.name}-${each.key}"
  namespace           = "AWS/ApplicationELB"
  metric_name         = each.value.name
  statistic           = each.value.stat
  dimensions          = { LoadBalancer = aws_lb.app.arn_suffix }
  period              = 60
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = each.value.threshold
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.ops.arn]
}
resource "aws_cloudwatch_dashboard" "app" {
  dashboard_name = local.name
  dashboard_body = jsonencode({ widgets = [for i, key in sort(keys(local.metrics)) : {
    type = "metric", x = i * 8, y = 0, width = 8, height = 6, properties = { region = var.region, title = key, period = 60, stat = local.metrics[key].stat,
    metrics = [["AWS/ApplicationELB", local.metrics[key].name, "LoadBalancer", aws_lb.app.arn_suffix]] }
  }] })
}
resource "aws_budgets_budget" "sandbox" {
  name         = "${local.name}-account"
  budget_type  = "COST"
  limit_amount = tostring(var.budget_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"
  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.alert_email]
  }
}
