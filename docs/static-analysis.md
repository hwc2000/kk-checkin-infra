# 정적 분석 결과와 조치 (Checkov 3.4.14, tflint 0.66.0 + aws ruleset 0.50.0)

## 요약

| 회차 | 도구 | 통과 | 실패 | 비고 |
|---|---|---|---|---|
| 1차 (12-12) | Checkov | 142 | 29 | 원본 `evidence/raw/checkov-1.txt` |
| 2차 (12-12, 3건 조치 후) | Checkov | 145 | 26 | 원본 `evidence/raw/checkov-2.txt` |
| 3차 (12-12 20:00, S4·복구 훈련 코드 추가 후) | Checkov | 161 | 30 | 원본 `evidence/raw/checkov-3.txt`. 늘어난 검사는 복구 훈련 DB 블록 몫이며, 그중 3건은 바로 조치 |
| 1차·3차 | tflint (recommended + aws) | 경고 0 | | |

## 조치한 항목 (3건)

| 체크 | 내용 | 조치 |
|---|---|---|
| CKV2_AWS_12 | VPC 기본 보안 그룹이 트래픽을 허용 | `aws_default_security_group`으로 규칙을 모두 비움 |
| CKV_AWS_300 | S3 수명주기에 실패한 업로드 정리 없음 | `abort_incomplete_multipart_upload` 1일 추가 |
| CKV_AWS_161 | RDS IAM 인증 꺼짐 | `iam_database_authentication_enabled = true` |

## 3차에 추가로 조치한 항목 (복구 훈련 DB, 3건)

| 체크 | 조치 |
|---|---|
| CKV2_AWS_60 | `copy_tags_to_snapshot = true` |
| CKV_AWS_226 | `auto_minor_version_upgrade = true` |
| CKV_AWS_129 | `enabled_cloudwatch_logs_exports = ["postgresql"]` |

복구 훈련 DB에 남은 4건(CKV_AWS_157 Multi-AZ, CKV_AWS_293 삭제 보호, CKV_AWS_353·CKV_AWS_118 모니터링)은 운영 DB와 같은 사유다. 측정 동안만 만들었다가 지우는 자원이라 더욱 해당된다. 그래서 아래 표의 26건 + 4건 = 30건이다.

## 조치하지 않은 항목과 사유 (26건 + 복구 훈련 DB 4건)
분류: **A 과제 제약**(도메인·기간) / **B 비용 트레이드오프**(우선순위 2: 비용 효율) / **C 설계상 의도** / **D 과제 수명에 맞지 않음**

| 체크 | 내용 | 분류 | 사유 / 상용화 시 조치 |
|---|---|---|---|
| CKV_AWS_2, CKV_AWS_378, CKV_AWS_103, CKV2_AWS_20 | ALB가 HTTPS가 아님 | A | 도메인이 없어 ACM 인증서를 발급할 수 없음. 테스트 기간 ALB 입구를 **내 IP/32로만** 제한해 노출을 줄임. 상용화 시 도메인 + ACM + HTTP→HTTPS 리다이렉트 |
| CKV2_AWS_28 | ALB 앞에 WAF 없음 | B | WAF 웹 ACL 월 고정비. 입구를 내 IP로 제한. 상용화 시 AWS 관리형 규칙 세트 적용 |
| CKV_AWS_157 | RDS Multi-AZ 아님 | B | **핵심 트레이드오프**. Multi-AZ는 DB 비용 약 2배. 단일 AZ + 자동 백업·PITR로 RTO를 측정해 SLO 안인지 확인 (`db_multi_az` 변수로 켤 수 있음) |
| CKV2_AWS_50 | Redis 자동 페일오버 없음 | C | 캐시는 죽어도 앱이 DB로 대체(차단기)하므로 SPOF가 아님. 복제본 비용 절감 |
| CKV_AWS_31 | Redis AUTH 토큰 없음 | C | 전송 암호화(TLS)는 켬. 접근은 앱 보안 그룹에서만 가능. AUTH 토큰을 넣으면 관리할 비밀값이 하나 더 늘어 하루 과제 범위에서 제외 |
| CKV_AWS_293, CKV_AWS_150 | RDS·ALB 삭제 보호 꺼짐 | D | 과제 요구사항 "destroy 후 apply 재생성"을 위해 의도적으로 끔. 운영이면 켬 |
| CKV_AWS_338 ×2 | 로그 보존 1년 미만(14일) | D | 과제 기간이 짧음. S3(규제) 시나리오를 고르면 12개월 보존으로 변경 대상 |
| CKV_AWS_158 ×2, CKV_AWS_145, CKV_AWS_136, CKV_AWS_191 | 로그 그룹·S3·ECR·Redis가 고객 관리 KMS 키가 아님 | B | 모두 AWS 관리 키로 **이미 암호화됨**. 고객 관리 키(CMK)는 키 비용·키 정책 관리가 추가됨. ALB 접근 로그 버킷은 AWS가 SSE-S3만 지원 |
| CKV_AWS_26 | SNS 토픽 암호화 없음 | C | AWS 관리 키(aws/sns)로 암호화하면 CloudWatch 알람이 토픽에 게시하지 못함. 알람 내용에 민감정보 없음 |
| CKV_AWS_353, CKV_AWS_118 | RDS Performance Insights·향상된 모니터링 꺼짐 | B | 기본 CloudWatch 지표(CPU·연결 수)로 병목 분석 충분. 필요하면 부하 테스트 때만 켬 |
| CKV_AWS_341 | IMDS 응답 홉 제한 2 | C | 컨테이너(브리지 네트워크) 안의 앱이 인스턴스 역할로 Secrets Manager를 읽으려면 2가 필요. IMDSv2(토큰 필수)는 켬 |
| CKV_AWS_21, CKV_AWS_144, CKV_AWS_18, CKV2_AWS_62 | 로그 버킷 버전 관리·지역 간 복제·접근 로그·이벤트 알림 없음 | D | ALB 접근 로그를 30일만 보관하는 버킷. 로그 버킷의 로그·복제는 과제 규모에 과함 |
| CKV_AWS_394 | 가용 영역 목록을 ID로 고정하지 않음 | C | 첫 2개 AZ만 `slice`로 쓰므로 AZ가 추가돼도 바뀌지 않음. 영향 낮음 |
