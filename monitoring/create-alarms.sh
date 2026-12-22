#!/bin/bash
# R5：建立 T14 心跳告警、T15 記憶體告警（已在 12/22 建好，這支是重建用）
# 用法：在 Token_running_Out 專案的 CloudShell（雪梨）執行 bash create-alarms.sh
set -euo pipefail
REGION=ap-southeast-2
INSTANCE=i-0fab2a79f150bfade
ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
TOPIC=arn:aws:sns:$REGION:$ACCOUNT:luanti-alarms
TAGS="Key=Project,Value=luanti-warmup Key=Team,Value=Token_running_Out"

# T14：Luanti 沒回報開機秒數就響（主機停機、容器掛掉都會觸發）；恢復時寄 OK
aws cloudwatch put-metric-alarm --region $REGION \
  --alarm-name luanti-heartbeat \
  --alarm-description "R5 T14: Luanti uptime metric stopped (host or container down)" \
  --namespace Luanti --metric-name minetest_core_server_uptime \
  --dimensions Name=job,Value=luanti \
  --statistic SampleCount --period 60 --evaluation-periods 3 --datapoints-to-alarm 2 \
  --threshold 1 --comparison-operator LessThanThreshold \
  --treat-missing-data breaching \
  --alarm-actions $TOPIC --ok-actions $TOPIC --tags $TAGS

# T15：記憶體超過 80%；恢復時寄 OK
aws cloudwatch put-metric-alarm --region $REGION \
  --alarm-name luanti-mem-high \
  --alarm-description "R5 T15: luanti-server memory above 80%" \
  --namespace CWAgent --metric-name mem_used_percent \
  --dimensions Name=InstanceId,Value=$INSTANCE \
  --statistic Average --period 60 --evaluation-periods 1 \
  --threshold 80 --comparison-operator GreaterThanThreshold \
  --treat-missing-data missing \
  --alarm-actions $TOPIC --ok-actions $TOPIC --tags $TAGS

aws cloudwatch describe-alarms --region $REGION --alarm-name-prefix luanti \
  --query 'MetricAlarms[].[AlarmName,StateValue]' --output table
