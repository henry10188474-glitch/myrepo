#!/bin/bash
# R5：檢查三種指標的來源都正常
echo "== 1. Luanti 在線人數（Prometheus）=="
curl -s --max-time 5 http://127.0.0.1:30001/metrics | grep -E "^minetest_core_(player_number|server_uptime)" \
  || echo "讀不到：確認 minetest.conf 有 prometheus_listener_address = 0.0.0.0:30001，且容器有開 127.0.0.1:30001 埠"

echo "== 2. 記憶體、硬碟 =="
free -m | head -2
df -h / /data 2>/dev/null

echo "== 3. CloudWatch agent 狀態 =="
sudo /opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl -a status | grep -E '"status"'

echo "== 4. 最近的玩家進出紀錄 =="
sudo grep -E "joins game|leaves game|times out" /data/luanti/debug.txt 2>/dev/null | tail -5 \
  || echo "找不到 /data/luanti/debug.txt"
