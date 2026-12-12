# 보안 그룹: "ALB → 앱 8000", "앱 → DB 5432", "앱 → Redis 6379"만 연다. SSH(22)는 어디에도 없다(SSM 사용)
resource "aws_security_group" "alb" {
  name        = "${var.project}-alb"
  description = "ALB: only entry point from users"
  vpc_id      = aws_vpc.main.id
  tags        = { Name = "${var.project}-alb-sg" }
}

resource "aws_vpc_security_group_ingress_rule" "alb_http" {
  for_each          = toset(var.allowed_ingress_cidrs)
  security_group_id = aws_security_group.alb.id
  description       = "HTTP from allowed clients"
  cidr_ipv4         = each.value
  from_port         = 80
  to_port           = 80
  ip_protocol       = "tcp"
}

resource "aws_vpc_security_group_egress_rule" "alb_to_app" {
  security_group_id            = aws_security_group.alb.id
  description                  = "ALB to app port only"
  referenced_security_group_id = aws_security_group.app.id
  from_port                    = 8000
  to_port                      = 8000
  ip_protocol                  = "tcp"
}

resource "aws_security_group" "app" {
  name        = "${var.project}-app"
  description = "App servers: reachable only from ALB"
  vpc_id      = aws_vpc.main.id
  tags        = { Name = "${var.project}-app-sg" }
}

resource "aws_vpc_security_group_ingress_rule" "app_from_alb" {
  security_group_id            = aws_security_group.app.id
  description                  = "App port from ALB only"
  referenced_security_group_id = aws_security_group.alb.id
  from_port                    = 8000
  to_port                      = 8000
  ip_protocol                  = "tcp"
}

# 나가는 통신: 초기값은 전부 허용(흔한 기본값). S4 대응에서 app_egress_restricted=true 로 좁힌다
resource "aws_vpc_security_group_egress_rule" "app_all" {
  count             = var.app_egress_restricted ? 0 : 1
  security_group_id = aws_security_group.app.id
  description       = "All outbound (initial default, tightened in S4)"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

resource "aws_vpc_security_group_egress_rule" "app_https" {
  count             = var.app_egress_restricted ? 1 : 0
  security_group_id = aws_security_group.app.id
  description       = "HTTPS for ECR, Secrets Manager, CloudWatch, SSM"
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = 443
  to_port           = 443
  ip_protocol       = "tcp"
}

resource "aws_vpc_security_group_egress_rule" "app_db" {
  count                        = var.app_egress_restricted ? 1 : 0
  security_group_id            = aws_security_group.app.id
  description                  = "PostgreSQL"
  referenced_security_group_id = aws_security_group.db.id
  from_port                    = 5432
  to_port                      = 5432
  ip_protocol                  = "tcp"
}

resource "aws_vpc_security_group_egress_rule" "app_redis" {
  count                        = var.app_egress_restricted ? 1 : 0
  security_group_id            = aws_security_group.app.id
  description                  = "Redis"
  referenced_security_group_id = aws_security_group.redis.id
  from_port                    = 6379
  to_port                      = 6379
  ip_protocol                  = "tcp"
}

resource "aws_security_group" "db" {
  name        = "${var.project}-db"
  description = "RDS: reachable only from app servers"
  vpc_id      = aws_vpc.main.id
  tags        = { Name = "${var.project}-db-sg" }
}

resource "aws_vpc_security_group_ingress_rule" "db_from_app" {
  security_group_id            = aws_security_group.db.id
  description                  = "PostgreSQL from app"
  referenced_security_group_id = aws_security_group.app.id
  from_port                    = 5432
  to_port                      = 5432
  ip_protocol                  = "tcp"
}

resource "aws_security_group" "redis" {
  name        = "${var.project}-redis"
  description = "ElastiCache: reachable only from app servers"
  vpc_id      = aws_vpc.main.id
  tags        = { Name = "${var.project}-redis-sg" }
}

resource "aws_vpc_security_group_ingress_rule" "redis_from_app" {
  security_group_id            = aws_security_group.redis.id
  description                  = "Redis from app"
  referenced_security_group_id = aws_security_group.app.id
  from_port                    = 6379
  to_port                      = 6379
  ip_protocol                  = "tcp"
}

# 기본 보안 그룹은 모든 규칙을 비워 둔다 (실수로 기본 SG에 붙은 자원이 통신하지 못하게) — Checkov CKV2_AWS_12 조치
resource "aws_default_security_group" "default" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "${var.project}-default-sg-locked" }
}
