#!/usr/bin/env bash
# Flow Logs에서 앱 서버 → VPC 밖, HTTPS 아닌 TCP 통신을 찾는다 (CloudWatch Logs Insights). 찾을 때까지 30초마다 반복.
# 사용법: find_egress.sh <시작 epoch> <결과파일>
set -uo pipefail
START="$1"; OUT="$2"
Q='fields @timestamp, srcAddr, dstAddr, dstPort, action | filter srcAddr like /^10\.20\.1[01]\./ and dstPort != 443 and protocol = 6 and not isIpv4InSubnet(dstAddr, "10.20.0.0/16") | sort @timestamp asc | limit 5'
for i in $(seq 1 30); do
  QID=$(aws logs start-query --log-group-name /kk-checkin/vpc-flow --start-time "$START" --end-time $(date +%s) --query-string "$Q" --query queryId --output text)
  for j in $(seq 1 20); do S=$(aws logs get-query-results --query-id "$QID" --query status --output text); [ "$S" = Complete ] && break; sleep 2; done
  N=$(aws logs get-query-results --query-id "$QID" --query 'length(results)' --output text)
  if [ "$N" != "0" ]; then
    echo "$(date '+%H:%M:%S') FOUND in flow logs ($N rows):" | tee -a "$OUT"
    aws logs get-query-results --query-id "$QID" --output json | python3 -c 'import sys,json
for r in json.load(sys.stdin)["results"]:
    m={x["field"]:x["value"] for x in r}; print(" ", m.get("@timestamp"), "app-subnet ->", "<외부 IP>", "port", m.get("dstPort"), m.get("action"))' | tee -a "$OUT"
    exit 0
  fi
  sleep 30
done
echo "$(date '+%H:%M:%S') not found within 15 min" | tee -a "$OUT"
