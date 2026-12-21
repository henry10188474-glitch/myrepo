#!/bin/bash
# R5：在遊戲伺服器上安裝並啟動 CloudWatch agent
# 用法：用 Session Manager 登入主機後，在 repo 的 monitoring 資料夾執行
#   sudo bash install-agent.sh
set -euo pipefail
cd "$(dirname "$0")"

dnf install -y amazon-cloudwatch-agent

ETC=/opt/aws/amazon-cloudwatch-agent/etc
cp cloudwatch-agent.json "$ETC/config.json"
cp prometheus.yaml "$ETC/prometheus.yaml"

/opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl \
  -a fetch-config -m ec2 -s -c "file:$ETC/config.json"

/opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl -a status
