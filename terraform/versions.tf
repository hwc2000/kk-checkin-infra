terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
  # state는 로컬(.gitignore로 제외). 1인 과제라 동시 수정이 없어 원격 state·잠금은 생략 (보고서 트레이드오프에 기록)
}

provider "aws" {
  region = var.region
  default_tags {
    tags = {
      Project     = var.project
      Environment = "assignment"
      Owner       = "student"
      ManagedBy   = "terraform"
    }
  }
}
