# 앱 계층: ECR 이미지 → EC2(Launch Template) → Auto Scaling Group(2개 AZ) ← ALB
resource "aws_ecr_repository" "app" {
  name                 = var.project
  image_tag_mutability = "IMMUTABLE" # 같은 태그를 덮어쓰지 못하게 (배포 이력 보존)
  force_delete         = true        # 과제: destroy 재현용
  image_scanning_configuration {
    scan_on_push = true
  }
}

locals {
  image         = "${aws_ecr_repository.app.repository_url}:${var.image_tag}"
  registry      = split("/", aws_ecr_repository.app.repository_url)[0]
  db_secret_arn = aws_db_instance.main.master_user_secret[0].secret_arn
  redis_url     = "rediss://${aws_elasticache_replication_group.main.primary_endpoint_address}:6379/0"
  app_log_group = "/${var.project}/app"
}

resource "aws_cloudwatch_log_group" "app" {
  name              = local.app_log_group
  retention_in_days = 14
}

# 인스턴스 역할: 이미지 받기, 이 DB 시크릿 하나만 읽기, 로그 쓰기, SSM 접속 — 최소 권한
resource "aws_iam_role" "app" {
  name = "${var.project}-app"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.app.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy" "app" {
  name = "app-least-privilege"
  role = aws_iam_role.app.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "EcrAuth"
        Effect   = "Allow"
        Action   = ["ecr:GetAuthorizationToken"]
        Resource = "*" # 이 API는 자원 단위 제한을 지원하지 않음
      },
      {
        Sid      = "EcrPullThisRepo"
        Effect   = "Allow"
        Action   = ["ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer", "ecr:BatchCheckLayerAvailability"]
        Resource = aws_ecr_repository.app.arn
      },
      {
        Sid      = "ReadDbSecretOnly"
        Effect   = "Allow"
        Action   = ["secretsmanager:GetSecretValue"]
        Resource = local.db_secret_arn
      },
      {
        Sid      = "WriteAppLogs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "${aws_cloudwatch_log_group.app.arn}:*"
      }
    ]
  })
}

resource "aws_iam_instance_profile" "app" {
  name = "${var.project}-app"
  role = aws_iam_role.app.name
}

data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

resource "aws_launch_template" "app" {
  name_prefix   = "${var.project}-app-"
  image_id      = data.aws_ssm_parameter.al2023.value
  instance_type = var.app_instance_type

  iam_instance_profile {
    arn = aws_iam_instance_profile.app.arn
  }
  vpc_security_group_ids = [aws_security_group.app.id]

  metadata_options {
    http_tokens                 = "required" # IMDSv2만 허용 (SSRF로 자격증명 훔치기 방지)
    http_put_response_hop_limit = 2          # 컨테이너 안에서 역할 자격증명을 받으려면 2 필요
    http_endpoint               = "enabled"
  }

  block_device_mappings {
    device_name = "/dev/xvda"
    ebs {
      volume_size = 30 # AL2023 AMI 스냅샷 최소 크기 이상
      volume_type = "gp3"
      encrypted   = true
    }
  }

  monitoring {
    enabled = true # 1분 단위 지표 (페일오버·부하 측정용)
  }

  user_data = base64encode(templatefile("${path.module}/templates/user_data.sh.tftpl", {
    region        = var.region
    registry      = local.registry
    image         = local.image
    log_group     = local.app_log_group
    db_host       = aws_db_instance.main.address
    db_secret_arn = local.db_secret_arn
    redis_url     = local.redis_url
    cache_enabled = var.cache_enabled
    db_pool_max   = var.db_pool_max
  }))

  tag_specifications {
    resource_type = "instance"
    tags          = { Name = "${var.project}-app" }
  }
  tag_specifications {
    resource_type = "volume"
    tags          = { Name = "${var.project}-app" }
  }
}

resource "aws_autoscaling_group" "app" {
  name                      = "${var.project}-app"
  vpc_zone_identifier       = aws_subnet.app[*].id
  min_size                  = var.app_min_size
  max_size                  = var.app_max_size
  desired_capacity          = var.app_min_size
  health_check_type         = "ELB" # ALB 헬스체크 실패도 교체 대상
  health_check_grace_period = 120
  target_group_arns         = [aws_lb_target_group.app.arn]
  default_instance_warmup   = 120

  launch_template {
    id      = aws_launch_template.app.id
    version = aws_launch_template.app.latest_version
  }

  # 새 버전 배포는 롤링: 최소 50%는 늘 서비스 중
  instance_refresh {
    strategy = "Rolling"
    preferences {
      min_healthy_percentage = 50
    }
  }

  enabled_metrics = ["GroupInServiceInstances", "GroupDesiredCapacity"]

  tag {
    key                 = "Name"
    value               = "${var.project}-app"
    propagate_at_launch = true
  }
}

resource "aws_autoscaling_policy" "cpu" {
  name                   = "${var.project}-cpu-target"
  autoscaling_group_name = aws_autoscaling_group.app.name
  policy_type            = "TargetTrackingScaling"
  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }
    target_value = var.cpu_target_percent
  }
}

# ALB: 2개 AZ의 공개 서브넷, L7 분산(라운드 로빈), /healthz 로 DB까지 확인
resource "aws_lb" "app" {
  name                       = "${var.project}-alb"
  load_balancer_type         = "application"
  subnets                    = aws_subnet.public[*].id
  security_groups            = [aws_security_group.alb.id]
  drop_invalid_header_fields = true
  idle_timeout               = 30

  access_logs {
    bucket  = aws_s3_bucket.alb_logs.id
    enabled = true
  }
  depends_on = [aws_s3_bucket_policy.alb_logs]
}

resource "aws_lb_target_group" "app" {
  name                 = "${var.project}-app"
  port                 = 8000
  protocol             = "HTTP"
  vpc_id               = aws_vpc.main.id
  deregistration_delay = 10 # 빠진 서버로 가는 요청을 오래 붙잡지 않는다
  health_check {
    path                = "/healthz"
    interval            = 5 # S1 2차 개선: 10초→5초. 죽은 서버로 요청을 보내는 시간(약 20초)을 줄인다
    timeout             = 3
    healthy_threshold   = 2
    unhealthy_threshold = 2 # 2번 연속 실패 → 약 10초 안에 제외 (1번 흔들림으로는 안 빠짐: 오탐 방지)
    matcher             = "200"
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.app.arn
  port              = 80
  protocol          = "HTTP" # 도메인이 없어 HTTPS(ACM) 생략 — 보고서 한계·상용화 항목에 기록
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app.arn
  }
}
