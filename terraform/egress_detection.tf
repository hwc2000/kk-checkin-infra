# S4 개선: 앱 서버가 인터넷으로 '예상 밖 포트'에 접속하면 알린다 (VPC Flow Logs → 지표 필터 → 알람)
# 앱 서버(10.20.1x.x)에서 VPC 밖으로, HTTPS(443)가 아닌 TCP 연결. 응답 트래픽(출발 포트 80/8000)은 제외.
# 패턴은 aws logs test-metric-filter 로 정상·비정상 예시 7줄에 시험해 비정상 2줄만 걸리는 것을 확인함
resource "aws_cloudwatch_log_metric_filter" "unexpected_egress" {
  count          = var.enable_flow_logs ? 1 : 0
  name           = "${var.project}-unexpected-egress"
  log_group_name = aws_cloudwatch_log_group.flow[0].name
  pattern        = "[version, account, eni, srcaddr=\"10.20.1*\", dstaddr!=\"10.20.*\", srcport!=80 && srcport!=8000, dstport!=443, protocol=6, packets, bytes, start, end, action, status]"
  metric_transformation {
    name          = "UnexpectedEgressFlows"
    namespace     = "KKCheckin/Security"
    value         = "1"
    default_value = "0"
  }
}

resource "aws_cloudwatch_metric_alarm" "unexpected_egress" {
  count             = var.enable_flow_logs ? 1 : 0
  alarm_name        = "${var.project}-unexpected-egress"
  alarm_description = "앱 서버가 허용하지 않은 외부 포트로 통신 시도 (S4: 비정상 외부 통신·유출 의심)"
  namespace         = "KKCheckin/Security"
  metric_name       = "UnexpectedEgressFlows"
  statistic         = "Sum"
  period            = 60
  # Flow Logs는 1~2분 늦게 도착해 지표가 '과거 시각'에 찍힌다. 최근 1분만 보면 늦게 온 값을 놓친다(실제로 놓침, S4).
  # 최근 5분 중 1개라도 넘으면 알람 → 늦게 도착한 값도 잡는다
  evaluation_periods  = 5
  datapoints_to_alarm = 1
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
}
