# 백업·복구 훈련 (RPO/RTO 측정용). 운영 DB는 그대로 두고, 자동 백업+트랜잭션 로그로 지정 시각의 복사본을 새로 만든다.
# 측정이 끝나면 restore_drill_time = "" 로 되돌려 삭제한다.
resource "aws_db_instance" "restore_drill" {
  count                  = var.restore_drill_time == "" ? 0 : 1
  identifier             = "${var.project}-db-restore-drill"
  instance_class         = var.db_instance_class
  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [aws_security_group.db.id]
  parameter_group_name   = aws_db_parameter_group.pg.name
  publicly_accessible    = false
  storage_encrypted      = true
  multi_az               = false
  skip_final_snapshot    = true
  deletion_protection    = false
  apply_immediately      = true
  # 운영 DB와 같은 기본 보호 설정 (Checkov CKV2_AWS_60, CKV_AWS_226, CKV_AWS_129)
  copy_tags_to_snapshot           = true
  auto_minor_version_upgrade      = true
  enabled_cloudwatch_logs_exports = ["postgresql"]
  # 비밀번호는 복원된 데이터 안의 것을 그대로 쓴다 (운영 DB와 같은 Secrets Manager 값으로 접속)

  restore_to_point_in_time {
    source_db_instance_identifier = aws_db_instance.main.identifier
    restore_time                  = var.restore_drill_time
  }

  timeouts {
    create = "60m"
  }
}

output "restore_drill_endpoint" {
  description = "복구 훈련 DB 주소 (없으면 빈 값)"
  value       = try(aws_db_instance.restore_drill[0].address, "")
}
