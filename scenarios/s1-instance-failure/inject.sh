#!/usr/bin/env bash
# S1 장애 주입: 프로브를 켠 채로 앱 서버 1대를 강제 종료하고, 회복될 때까지 기록한다.
# 사용법: scenarios/s1-instance-failure/inject.sh <결과폴더> <프로브 초>
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT="$1"; SECS="${2:-420}"; mkdir -p "$OUT"
URL="$(terraform -chdir=terraform output -raw service_url)/users/1/stats"
ASG="$(terraform -chdir=terraform output -raw asg_name)"
log(){ echo "$(date '+%H:%M:%S.%3N') $*" | tee -a "$OUT/events.log"; }
log "probe start (5Hz, ${SECS}s)"
python3 scripts/probe.py --url "$URL" --out "$OUT/probe.csv" --hz 5 --seconds "$SECS" &
PROBE=$!
sleep 30
IID=$(aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$ASG" \
  --query 'AutoScalingGroups[0].Instances[?LifecycleState==`InService`]|[0].InstanceId' --output text)
log "INJECT: terminate $IID (새벽 서버 1대 고장 재현)"
aws ec2 terminate-instances --instance-ids "$IID" --query 'TerminatingInstances[0].CurrentState.Name' --output text | sed 's/^/  state: /' | tee -a "$OUT/events.log"
wait $PROBE
log "probe end"
python3 scripts/probe.py --report "$OUT/probe.csv" | tee "$OUT/report.txt"
