#!/usr/bin/env bash
# 앱 서버 안(SSM)에서 DB의 체크인 건수와 마지막 기록 시각을 확인한다. DB는 사설망이라 앱 서버를 거쳐야 닿는다.
# 사용법: scripts/db_check.sh <DB 주소> [SQL]  (SQL 기본: 건수와 마지막 기록 시각)
set -euo pipefail
cd "$(dirname "$0")/../terraform"
HOST="$1"; SQL="${2:-select count(*), max(created_at) from checkins}"; ASG=$(terraform output -raw asg_name)
IID=$(aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$ASG" --query 'AutoScalingGroups[0].Instances[?LifecycleState==`InService`]|[0].InstanceId' --output text)
PY='import os,json,boto3,psycopg
s=json.loads(boto3.client("secretsmanager",region_name=os.environ["AWS_REGION"]).get_secret_value(SecretId=os.environ["DB_SECRET_ARN"])["SecretString"])
c=psycopg.connect(host=os.environ["CHECK_HOST"],dbname="checkin",user=s["username"],password=s["password"],sslmode="require",connect_timeout=5)
print(c.execute(os.environ["CHECK_SQL"]).fetchall())'
B64=$(printf '%s' "$PY" | base64 -w0)
PARAMS=$(python3 -c 'import json,sys;print(json.dumps({"commands":[f"echo {sys.argv[1]} | base64 -d > /tmp/dbcheck.py && docker cp /tmp/dbcheck.py app:/tmp/dbcheck.py && docker exec -e CHECK_HOST={sys.argv[2]} -e CHECK_SQL=\"{sys.argv[3]}\" app python /tmp/dbcheck.py"]}))' "$B64" "$HOST" "$SQL")
CMD_ID=$(aws ssm send-command --instance-ids "$IID" --document-name AWS-RunShellScript --parameters "$PARAMS" --query Command.CommandId --output text)
aws ssm wait command-executed --command-id "$CMD_ID" --instance-id "$IID" 2>/dev/null || true
aws ssm get-command-invocation --command-id "$CMD_ID" --instance-id "$IID" --query '[Status,StandardOutputContent,StandardErrorContent]' --output text | tr -s '\n\t' ' '; echo
