variable "project" {
  description = "자원 이름 앞에 붙는 프로젝트 이름"
  type        = string
  default     = "kk-checkin"
}

variable "region" {
  description = "AWS 리전"
  type        = string
  default     = "ap-southeast-2"
}

variable "vpc_cidr" {
  description = "VPC 주소 범위"
  type        = string
  default     = "10.20.0.0/16"
}

variable "allowed_ingress_cidrs" {
  description = "ALB(유일한 입구)에 접속을 허용할 주소 범위. 테스트 기간엔 내 IP만 넣어 공격 표면을 줄인다"
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "app_instance_type" {
  description = "앱 EC2 크기"
  type        = string
  default     = "t3.small"
  validation {
    condition     = contains(["t3.micro", "t3.small", "t3.medium"], var.app_instance_type)
    error_message = "과제 예산을 위해 t3.micro / t3.small / t3.medium 만 허용합니다."
  }
}

variable "app_min_size" {
  description = "앱 서버 최소 대수. 2 이상이어야 한 대가 죽어도 서비스가 유지된다 (S1 시나리오 '개선 전'은 1로 재현)"
  type        = number
  default     = 2
}

variable "app_max_size" {
  description = "앱 서버 최대 대수 (오토스케일 상한, 비용 상한)"
  type        = number
  default     = 4
}

variable "cpu_target_percent" {
  description = "오토스케일 목표 CPU 사용률(%)"
  type        = number
  default     = 60
}

variable "image_tag" {
  description = "배포할 앱 이미지 태그 (ECR). v2 = DB 비밀번호 교체 대응 + 연결 상한, v3 = 연결 확인 후 대여"
  type        = string
  default     = "v3"
}

variable "cache_enabled" {
  description = "통계 조회 캐시 사용 여부 (부하 테스트에서 끄고/켜서 전후 비교)"
  type        = bool
  default     = true
}

variable "db_instance_class" {
  description = "RDS 크기"
  type        = string
  default     = "db.t4g.micro"
}

variable "db_multi_az" {
  description = "RDS Multi-AZ(대기 DB). 비용 약 2배라 기본은 끔 — 단일 AZ + 시점 복구(PITR)로 RTO를 측정하는 트레이드오프"
  type        = bool
  default     = false
}

variable "db_backup_retention_days" {
  description = "RDS 자동 백업 보존 일수 (0이면 PITR 불가)"
  type        = number
  default     = 1
  validation {
    condition     = var.db_backup_retention_days >= 1
    error_message = "백업·복구(RPO/RTO) 측정을 위해 1일 이상이어야 합니다."
  }
}

variable "redis_node_type" {
  description = "ElastiCache 노드 크기"
  type        = string
  default     = "cache.t4g.micro"
}

variable "app_egress_restricted" {
  description = "앱 서버의 나가는 통신 제한. false=전부 허용(S4 이전), true=HTTPS·DB·Redis만 (S4 대응으로 변경)"
  type        = bool
  default     = true
}

variable "enable_flow_logs" {
  description = "VPC Flow Logs (비정상 외부 통신 탐지용)"
  type        = bool
  default     = true
}

variable "alert_email" {
  description = "알람 메일 주소. 비워 두면 구독을 만들지 않는다 (실제 값은 terraform.tfvars에만)"
  type        = string
  default     = ""
}

variable "restore_drill_time" {
  description = "백업·복구 훈련: 이 시각(RFC3339 UTC)으로 시점 복구한 DB를 따로 만든다. 빈 문자열이면 만들지 않는다"
  type        = string
  default     = ""
}

variable "db_pool_max" {
  description = "앱 프로세스당 DB 연결 상한. app_max_size × 프로세스 2 × 이 값 < DB 최대 연결(db.t4g.micro = 79) 이어야 한다"
  type        = number
  default     = 4
}
