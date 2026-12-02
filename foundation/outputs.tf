output "platform" {
  value = {
    name           = local.name
    region         = var.region
    account        = var.account_id
    repo           = aws_ecr_repository.app.repository_url
    cluster        = aws_ecs_cluster.app.arn
    target         = aws_lb_target_group.app.arn
    db             = aws_db_instance.app.address
    url            = "https://${var.hostname}/"
    subnets        = module.net.tasks_subnets
    task_sg        = module.net.tasks_sg
    bootstrap      = aws_ecs_task_definition.bootstrap.arn
    task_role      = aws_iam_role.app.arn
    execution_role = aws_iam_role.execution.arn
    deploy_role    = aws_iam_role.release.arn
    logs           = local.logs
  }
}
