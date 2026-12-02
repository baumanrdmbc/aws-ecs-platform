output "endpoint" { value = local.p.url }
output "service" { value = aws_ecs_service.app.name }
