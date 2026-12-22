#!/bin/bash
# R5：在遊戲伺服器（Ubuntu 24.04）上安裝並啟動 CloudWatch agent
# 用法：用 Session Manager 登入主機後，在本資料夾執行
#   sudo bash install-agent.sh
set -euo pipefail
cd "$(dirname "$0")"

if ! command -v /opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl >/dev/null 2>&1; then
  ARCH=$(dpkg --print-architecture)   # amd64 或 arm64
  curl -fsSL -o /tmp/amazon-cloudwatch-agent.deb \
    "https://s3.amazonaws.com/amazoncloudwatch-agent/ubuntu/${ARCH}/latest/amazon-cloudwatch-agent.deb"
  dpkg -i -E /tmp/amazon-cloudwatch-agent.deb
fi

ETC=/opt/aws/amazon-cloudwatch-agent/etc
cp cloudwatch-agent.json "$ETC/config.json"
cp prometheus.yaml "$ETC/prometheus.yaml"

/opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl \
  -a fetch-config -m ec2 -s -c "file:$ETC/config.json"

/opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl -a status
