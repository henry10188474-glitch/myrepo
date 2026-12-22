# monitoring

R5 監控工程師（任務 T12～T15）與 R6 紀錄稽核工程師放的東西。

| 檔案 | 用途 |
|---|---|
| `cloudwatch-agent.json` | agent 設定：記憶體、硬碟、Luanti 在線人數，另外把 `debug.txt` 送進 Logs（給 R6） |
| `prometheus.yaml` | 叫 agent 每分鐘讀一次 Luanti 的指標 |
| `install-agent.sh` | 在主機上一次裝好並啟動 agent |
| `check.sh` | 檢查指標來源是否都正常 |
| `ec2-stopped-event-pattern.json` | T14 停機通知用的 EventBridge 事件模式 |
| `dashboard-luanti-ops.json` | 儀表板 `luanti-ops` 的原始碼（CloudWatch → 儀表板 → 動作 → 檢視/編輯來源，可直接貼回） |
| `create-alarms.sh` | 重建 T14 心跳告警、T15 記憶體告警（在 CloudShell 執行） |

## 目前狀態（12/22 建置完成）

主機：luanti-server `i-0fab2a79f150bfade`，Ubuntu 24.04，雪梨 ap-southeast-2。以下資源都貼了標籤 `Project = luanti-warmup`、`Team = Token_running_Out`。

| 任務 | 狀態 | 建好的東西 |
|---|---|---|
| T12 | ✅ | CloudWatch agent 已在主機執行；CloudWatch 有 `CWAgent`（mem_used_percent、disk_used_percent）和 `Luanti`（minetest_core_player_number、minetest_core_server_uptime）兩個命名空間 |
| T13 | ✅（第 5 張待 R6） | 儀表板 `luanti-ops`：在線人數、CPU、記憶體、硬碟；「玩家加入次數」等 R6 的篩選器 |
| T14 | ✅ | SNS 主題 `luanti-alarms`；告警 `luanti-heartbeat`（遺失資料視為異常，ALARM 和 OK 都寄信）；EventBridge 規則 `luanti-ec2-stopped` |
| T15 | ✅ | 告警 `luanti-mem-high`（> 80%，ALARM 和 OK 都寄信） |
| Day 2 | ⏳ | 受控測試：停啟主機驗 T14、調低門檻驗 T15，記錄時間與截圖 |

要收告警信的組員，請把 Email 給 R5 加進 `luanti-alarms`，並記得點確認信。

## 已經查證過的事實（Luanti 5.15.1、linuxserver 映像檔）

- linuxserver/luanti 映像檔編譯時有開 `ENABLE_PROMETHEUS=1`，所以**在線人數讀得到**。
- 在線人數的指標名稱是 `minetest_core_player_number`，伺服器開機秒數是 `minetest_core_server_uptime`。
- 指標預設只聽容器裡的 `127.0.0.1:30000`，主機讀不到，所以要改設定（見「要請 R2 改的地方」）。
- 設定檔在主機的 `/data/luanti/main-config/minetest.conf`。
- 玩家加入的 log 字串是 `<名字> [<IP>] joins game.`，離開是 `leaves game.` 或 `times out.`（給 R6 做篩選器）。

## 要請別人先做的事

| 找誰 | 要做什麼 |
|---|---|
| R2 | 照下面「要請 R2 改的地方」改兩處，重開容器 |
| R4 | EC2 的角色加上受管政策 `CloudWatchAgentServerPolicy` |
| R3 | 角色加上 `AmazonSSMManagedInstanceCore`，讓大家能用 Session Manager 登入 |
| R1 | 給全組的信箱清單 |

### 要請 R2 改的地方

1. `/data/luanti/main-config/minetest.conf` 加一行：

   ```
   prometheus_listener_address = 0.0.0.0:30001
   ```

2. docker-compose 的 `ports` 多加一行（只綁本機，玩家連不到，安全群組不用開）。主機上的 `/opt/luanti/docker-compose.yml`、repo 的 `server/docker-compose.yml`、`server/cloudformation.yaml` 三處都要改：

   ```yaml
   ports:
     - "30000:30000/udp"
     - "127.0.0.1:30001:30001/tcp"
   ```

改完在主機的 `/opt/luanti` 執行 `sudo docker compose up -d`。

## 步驟

### 0. SNS 通知管道（開服前就能做）
1. SNS → 主題 → 建立主題：類型選「標準」，名稱 `luanti-alarms`。
2. 為每位組員建立一個「電子郵件」訂閱。
3. 每個人都要去信箱點 **Confirm subscription**。沒點的人收不到告警。

### T12 收指標
1. 用 Session Manager 登入主機（EC2 → 連線 → Session Manager）。主機是 Ubuntu 24.04，repo 是私人的，主機上不能直接 clone，所以把 `cloudwatch-agent.json`、`prometheus.yaml`、`install-agent.sh`、`check.sh` 四個檔的內容貼到主機的 `~/monitoring/`，然後：
   ```bash
   cd ~/monitoring
   sudo bash install-agent.sh
   bash check.sh
   ```
2. 約 2～3 分鐘後到 CloudWatch → 指標 → 所有指標，確認：
   - `CWAgent`：`mem_used_percent`、`disk_used_percent`
   - `Luanti`：`minetest_core_player_number`
3. 驗收截圖：三種指標都看得到。

### T13 儀表板
CloudWatch → 儀表板 → 建立，名稱 `luanti-ops`，加 5 個折線圖：

| 標題 | 指標 |
|---|---|
| 目前在線人數 | Luanti → `minetest_core_player_number` |
| CPU 使用率 | EC2 → 每個執行個體 → `CPUUtilization` |
| 記憶體使用率 | CWAgent → `mem_used_percent` |
| 硬碟使用率 | CWAgent → `disk_used_percent` |
| 玩家加入次數 | R6 做好篩選器後的指標 |

儀表板上的圖要標清楚：
- 取樣週期（1 分鐘）和 Instance ID。
- 「目前在線人數」和「累計加入次數」要分開，不要混在同一張圖。

### T14 伺服器停擺告警
機器一停就沒有指標進來，一般告警只會停在「資料不足」，不會響。所以分兩層做：

**主要：服務心跳告警（會 ALARM，也會回到 OK）**

> 已用 `create-alarms.sh` 建好。以下是在主控台手動建立的對應設定，供參考。

1. CloudWatch → 建立警示，指標選 Luanti → `minetest_core_server_uptime`。
   這個指標只有 Luanti 正常運作時才有資料，所以主機停機、容器掛掉都抓得到。
2. 統計：樣本數（SampleCount），期間 1 分鐘，條件 `< 1`，3 個資料點中有 2 個符合就觸發。
3. 「遺失資料處理」選**視為違規（breaching）**。
4. 通知：「警示中」和「好」兩個狀態都送到 `luanti-alarms`，這樣恢復時也會寄信。
5. 名稱：`luanti-heartbeat`。

**輔助：停機當下馬上通知**
1. EventBridge → 規則 → 建立規則，名稱 `luanti-ec2-stopped`。
2. 事件模式選「自訂模式（JSON 編輯器）」，貼上 `ec2-stopped-event-pattern.json` 的內容。
3. 目標選 SNS 主題 `luanti-alarms`。

驗收：在核准的時間窗口跟 R2 停啟一次。告警要依序 ALARM → 全組收到信 → 開機後回到 OK，記下每一步的時間。

### T15 記憶體告警
CloudWatch → 建立警示：
- 指標：CWAgent → `mem_used_percent`
- 條件：> 80，期間 1 分鐘，1 個資料點
- 通知：「警示中」和「好」兩個狀態都送到 `luanti-alarms`
- 名稱：`luanti-mem-high`

測試方法（照組內計畫，優先用第 1 種）：
1. **暫時調低門檻**：例如先改成 > 20，讓它響一次，收到信後改回 80。門檻改過、什麼時候改回來都要記錄。
2. **真的灌記憶體**：要先經老師同意，而且只能在自己組的主機上跑，3 分鐘後會自動停止：
   ```bash
   sudo apt-get install -y stress-ng
   stress-ng --vm 1 --vm-bytes 85% -t 180
   ```

## 兩日時程（對照組內建置計畫）

| 時間 | R5 要完成的事 |
|---|---|
| D1 09:00–09:30 | 跟大家確認指標方案（本資料夾）和告警門檻 |
| D1 09:30–11:00 | 建 SNS 主題 `luanti-alarms`，全組點確認信；請 R4 加 `CloudWatchAgentServerPolicy` |
| D1 11:00–12:00 | 確認 agent 裝得起來、權限正常，`curl 127.0.0.1:30001/metrics` 讀得到 |
| D1 13:00–15:00 | T12 三種指標進 CloudWatch；做出初版儀表板 |
| D1 15:00–16:30 | T13 儀表板五項；T14 心跳告警與 EventBridge；T15 記憶體告警 |
| D1 16:30–18:00 | G2 驗收：3 種指標、SNS 訂閱、儀表板 |
| D2 09:30–11:00 | T14、T15 受控測試（停啟、調低門檻） |
| D2 11:00–12:00 | 量告警時間；在線人數 0→1→2→1 是否跟實際一致 |
| D2 13:00–15:00 | 確認儀表板五項、通知收件人與時間線 |
| D2 16:30–18:00 | 交付儀表板截圖、告警名稱、Alarm history、通知紀錄 |

## 證據怎麼存
- 檔名用 `Txx_YYYYMMDD-HHMM_組員代號`，例如 `T14_20261223-1015_S05.png`。
- 截圖前遮掉 Email、帳號 ID。
- T12：CloudWatch 指標頁看得到三種指標的最新資料。
- T13：儀表板全畫面。
- T14：Alarm history（ALARM→OK）＋告警信時間。
- T15：Alarm history＋告警信，註明測試門檻和最終門檻。

## 與 R6 的分工
- `cloudwatch-agent.json` 已經把 `/data/luanti/debug.txt` 送到 log group `/luanti/server`。R6 做 T16、T17 直接用這個 log group，不用另外裝 agent。
- R6 做好「玩家加入次數」的篩選器後，把 namespace 和指標名稱告訴 R5，放進儀表板。
- agent 設定只有這一份，要改的話兩人一起改，改完重跑 `install-agent.sh`。

## 比賽時（第三幕）
- 盯著儀表板和信箱，收到告警就立刻通知 R1，並記下**發現時間**。
- E1 停機：收到 EventBridge 通知。E2 灌記憶體：收到 `luanti-mem-high`。
