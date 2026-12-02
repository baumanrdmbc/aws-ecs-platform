terraform {
  required_version = ">= 1.10, < 2"
  required_providers { aws = { source = "hashicorp/aws", version = "~> 5.100.0" } }
}
data "terraform_remote_state" "foundation" {
  backend = "local"
  config  = { path = "${path.module}/../foundation/terraform.tfstate" }
}
locals { p = data.terraform_remote_state.foundation.outputs.platform }
provider "aws" {
  region              = local.p.region
  allowed_account_ids = [local.p.account]
}
resource "aws_ecs_task_definition" "app" {
  family                   = local.p.name
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = "256"
  memory                   = "512"
  task_role_arn            = local.p.task_role
  execution_role_arn       = local.p.execution_role
  container_definitions = jsonencode([{
    name             = "web", image = "${local.p.repo}@${var.image_digest}", essential = true,
    portMappings     = [{ containerPort = 8080, protocol = "tcp" }],
    logConfiguration = local.p.logs,
    environment      = [{ name = "DB_HOST", value = local.p.db }, { name = "RELEASE", value = var.image_digest }, { name = "FAIL_HEALTH", value = "0" }]
  }])
}
resource "aws_ecs_service" "app" {
  name                               = local.p.name
  cluster                            = local.p.cluster
  task_definition                    = aws_ecs_task_definition.app.arn
  desired_count                      = 2
  launch_type                        = "FARGATE"
  deployment_minimum_healthy_percent = 100
  deployment_maximum_percent         = 200
  health_check_grace_period_seconds  = 30
  wait_for_steady_state              = true
  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }
  network_configuration {
    subnets          = local.p.subnets
    security_groups  = [local.p.task_sg]
    assign_public_ip = false
  }
  load_balancer {
    target_group_arn = local.p.target
    container_name   = "web"
    container_port   = 8080
  }
  # GitHub owns subsequent revisions. Keep Terraform responsible for service topology.
  lifecycle { ignore_changes = [task_definition] }
}
