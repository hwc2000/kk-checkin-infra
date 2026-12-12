#!/usr/bin/env bash
# 측정 구간의 서버 쪽 지표를 CloudWatch에서 뽑는다. 사용법: scripts/cw_window.sh "2026-12-12T18:19:00+09:00" "2026-12-12T18:24:00+09:00"
set -euo pipefail
cd "$(dirname "$0")/../terraform"
S="$1"; E="$2"
TG=$(terraform output -raw target_group_arn); TGS=${TG##*:}
ALB=$(aws elbv2 describe-target-groups --target-group-arns "$TG" --query 'TargetGroups[0].LoadBalancerArns[0]' --output text); ALBS=$(echo "$ALB" | sed -E 's#.*:loadbalancer/##')
ASG=$(terraform output -raw asg_name); DB=$(terraform output -raw db_identifier)
q(){ aws cloudwatch get-metric-statistics --start-time "$S" --end-time "$E" --period 60 "$@" --output json \
  | python3 -c 'import sys,json;d=json.load(sys.stdin)["Datapoints"];k=[x for x in d[0] if x not in("Timestamp","Unit")][0] if d else None;v=[x[k] if not isinstance(x.get(k),dict) else list(x[k].values())[0] for x in d] if d else [];print(f"max={max(v):.3f} avg={sum(v)/len(v):.3f} n={len(v)}" if v else "no data")'; }
echo "ALB 응답시간 p95(초, 서버쪽): $(q --namespace AWS/ApplicationELB --metric-name TargetResponseTime --dimensions Name=LoadBalancer,Value=$ALBS --extended-statistics p95)"
echo "ALB 요청 수/분:            $(q --namespace AWS/ApplicationELB --metric-name RequestCount --dimensions Name=LoadBalancer,Value=$ALBS --statistics Sum)"
echo "앱 EC2 CPU% (ASG 평균):     $(q --namespace AWS/EC2 --metric-name CPUUtilization --dimensions Name=AutoScalingGroupName,Value=$ASG --statistics Average)"
echo "앱 EC2 CPU% (ASG 최대):     $(q --namespace AWS/EC2 --metric-name CPUUtilization --dimensions Name=AutoScalingGroupName,Value=$ASG --statistics Maximum)"
echo "RDS CPU%:                  $(q --namespace AWS/RDS --metric-name CPUUtilization --dimensions Name=DBInstanceIdentifier,Value=$DB --statistics Maximum)"
echo "RDS 연결 수:               $(q --namespace AWS/RDS --metric-name DatabaseConnections --dimensions Name=DBInstanceIdentifier,Value=$DB --statistics Maximum)"
echo "Redis CPU%:                $(q --namespace AWS/ElastiCache --metric-name EngineCPUUtilization --dimensions Name=CacheClusterId,Value=kk-checkin-cache-001 --statistics Maximum)"
echo "Redis 히트/분:             $(q --namespace AWS/ElastiCache --metric-name CacheHits --dimensions Name=CacheClusterId,Value=kk-checkin-cache-001 --statistics Sum)"
echo "Redis 미스/분:             $(q --namespace AWS/ElastiCache --metric-name CacheMisses --dimensions Name=CacheClusterId,Value=kk-checkin-cache-001 --statistics Sum)"
