output "service_url" {
  description = "서비스 주소 (ALB)"
  value       = "http://${aws_lb.app.dns_name}"
}

output "ecr_repository_url" {
  description = "앱 이미지 저장소 (scripts/push-image.sh 에서 사용)"
  value       = aws_ecr_repository.app.repository_url
}

output "asg_name" {
  description = "앱 Auto Scaling Group 이름 (장애 주입·측정용)"
  value       = aws_autoscaling_group.app.name
}

output "target_group_arn" {
  description = "ALB 대상 그룹 (헬스 상태 조회용)"
  value       = aws_lb_target_group.app.arn
}

output "db_identifier" {
  description = "RDS 식별자 (백업·복구 측정용)"
  value       = aws_db_instance.main.identifier
}

output "db_secret_arn" {
  description = "DB 비밀번호가 든 Secrets Manager ARN (값이 아니라 위치)"
  value       = local.db_secret_arn
}

output "dashboard_url" {
  description = "CloudWatch 대시보드"
  value       = "https://${var.region}.console.aws.amazon.com/cloudwatch/home?region=${var.region}#dashboards/dashboard/${aws_cloudwatch_dashboard.main.dashboard_name}"
}
