# 데이터 계층: RDS PostgreSQL(단일 AZ + 자동 백업·PITR) + ElastiCache Redis(통계 캐시)
resource "aws_db_subnet_group" "main" {
  name       = "${var.project}-db"
  subnet_ids = aws_subnet.db[*].id
}

resource "aws_db_parameter_group" "pg" {
  name   = "${var.project}-pg16"
  family = "postgres16"
  parameter {
    name         = "rds.force_ssl" # 전송 구간 암호화 강제
    value        = "1"
    apply_method = "pending-reboot" # 정적 파라미터: 안 적으면 plan마다 변경으로 잡힘
  }
  parameter {
    name  = "log_connections" # 접속 기록 (감사)
    value = "1"
  }
}

resource "aws_db_instance" "main" {
  identifier                          = "${var.project}-db"
  engine                              = "postgres"
  engine_version                      = "16"
  instance_class                      = var.db_instance_class
  allocated_storage                   = 20
  storage_type                        = "gp3"
  storage_encrypted                   = true # 저장 구간 암호화
  db_name                             = "checkin"
  username                            = "checkin_admin"
  manage_master_user_password         = true # 비밀번호를 Secrets Manager가 만들고 보관 → 코드·tfvars·state 평문에 없음
  db_subnet_group_name                = aws_db_subnet_group.main.name
  vpc_security_group_ids              = [aws_security_group.db.id]
  parameter_group_name                = aws_db_parameter_group.pg.name
  publicly_accessible                 = false
  multi_az                            = var.db_multi_az
  backup_retention_period             = var.db_backup_retention_days
  backup_window                       = "17:00-17:30" # UTC = 한국 02:00 (피크 아님)
  copy_tags_to_snapshot               = true
  auto_minor_version_upgrade          = true
  enabled_cloudwatch_logs_exports     = ["postgresql"]
  iam_database_authentication_enabled = true  # Checkov CKV_AWS_161 조치 (IAM 토큰 로그인 경로 확보)
  deletion_protection                 = false # 과제: destroy → apply 재현을 위해 끔 (운영이면 true)
  skip_final_snapshot                 = true  # 과제: 비용·재현을 위해 생략 (운영이면 false)
  apply_immediately                   = true
}

resource "aws_elasticache_subnet_group" "main" {
  name       = "${var.project}-cache"
  subnet_ids = aws_subnet.app[*].id
}

resource "aws_elasticache_replication_group" "main" {
  replication_group_id       = "${var.project}-cache"
  description                = "stats cache for ${var.project}"
  engine                     = "redis"
  engine_version             = "7.1"
  node_type                  = var.redis_node_type
  num_cache_clusters         = 1 # 캐시는 날아가도 DB로 대체되므로 1대 (SPOF 아님: 느려질 뿐)
  port                       = 6379
  subnet_group_name          = aws_elasticache_subnet_group.main.name
  security_group_ids         = [aws_security_group.redis.id]
  at_rest_encryption_enabled = true
  transit_encryption_enabled = true
  automatic_failover_enabled = false
  apply_immediately          = true
}
