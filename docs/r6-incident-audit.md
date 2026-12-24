# R6 稽核設定與查詢

R6 紀錄稽核工程師（T16～T19）的篩選器、告警設定和 Logs Insights 查詢，以及比賽第三幕（E1～E6）查「是誰、幾點、從哪台機器、做了什麼」的步驟。全部在雪梨 ap-southeast-2。建置步驟見 `R6_README.md`。

## 一、資料在哪裡

| 群組 | 內容 | 誰送進來 | 用來查 |
|---|---|---|---|
| `/luanti/cloudtrail` | CloudTrail 管理事件＋備份桶寫入／刪除 | 追蹤 `luanti-trail` | E1～E4、追到是哪一組 |
| `/luanti/server` | 遊戲 log（`/data/luanti/debug.txt`），串流名稱是執行個體 ID | R5 的 `cloudwatch-agent.json` | T16、客訴、E5、E6 |

| 事故 | 去哪裡查 |
|---|---|
| E1 停機、E2 灌記憶體、E3 改防火牆 | CloudTrail 事件歷史記錄（快）＋ Logs Insights（完整） |
| E4 刪備份 | 只能用 Logs Insights（資料事件，事件歷史記錄查不到）；告警 `luanti-backup-deleted` 會寄信 |
| 追到是哪一組（AssumeRole） | Logs Insights |
| E5 拆房子、E6 鬧場 | Logs Insights（遊戲 log，不在 CloudTrail） |

## 二、比賽前要先拿到

| 項目 | 找誰 | 用途 |
|---|---|---|
| 我們帳號裡**事故角色的名稱**（例如 `cxcxc-warmup-incident`） | R7 | 查詢裡的 `<事故角色名>`，看到它就是攻擊手 |
| **上一組（攻擊我們的那組）的帳號 ID** | R7 | 和 `AssumeRole` 查到的來源帳號對照 |

## 三、CloudTrail 資料事件（T19）

追蹤 `luanti-trail` →「資料事件」的進階事件選取器。主控台畫面上只要設 `readOnly`、`resources.ARN` 兩列，`eventCategory`、`resources.type` 會自動帶入；儲存後展開「JSON 檢視」應該長這樣：

```json
[
  {
    "name": "luanti-backup-writes",
    "fieldSelectors": [
      { "field": "eventCategory", "equals": ["Data"] },
      { "field": "resources.type", "equals": ["AWS::S3::Object"] },
      { "field": "readOnly", "equals": ["false"] },
      { "field": "resources.ARN", "startsWith": ["arn:aws:s3:::<備份桶>/"] }
    ]
  }
]
```

- `readOnly = false`：只記寫入和刪除，不記讀取，省資料事件費用
- `resources.ARN` 最後的 `/` 不能少；備份桶名照 R4 的規定不寫進 Git
- 這些紀錄會跟管理事件一起進 `/luanti/cloudtrail`，用下面的 `R6-E4` 查；測試見「十三、演練」

## 四、指標篩選器與告警

### `sg-changes`（T18，群組 `/luanti/cloudtrail`）

```
{ ($.eventName = AuthorizeSecurityGroupIngress) || ($.eventName = RevokeSecurityGroupIngress) || ($.eventName = AuthorizeSecurityGroupEgress) || ($.eventName = RevokeSecurityGroupEgress) || ($.eventName = ModifySecurityGroupRules) || ($.eventName = DeleteSecurityGroup) }
```

- 指標：`Luanti` / `SecurityGroupChanges`，值 1，預設 0，沒有維度
- 告警 `luanti-sg-changed`：總和、1 分鐘、≥ 1、1/1 個資料點，遺失資料視為良好，通知 `luanti-alarms`

### `backup-deletes`（E4 通知，群組 `/luanti/cloudtrail`）

```
{ ($.eventSource = "s3.amazonaws.com") && (($.eventName = DeleteObject) || ($.eventName = DeleteObjects)) }
```

- 指標：`Luanti` / `BackupDeletes`，值 1，預設 0，沒有維度
- 告警 `luanti-backup-deleted`：總和、1 分鐘、≥ 1、1/1 個資料點，遺失資料視為良好，通知 `luanti-alarms`
- 只會抓到備份桶：資料事件只記備份桶。R4 的備份腳本不會刪 S3 檔案、生命週期規則沒有設到期刪除，所以平常不會誤報；自己演練或清理測試檔時會響，屬正常

### `player-joins`（T17，群組 `/luanti/server`）

```
"joins game"
```

- 指標：`Luanti` / `PlayerJoins`，值 1，預設 0，沒有維度
- 只計算篩選器建立之後的 log

## 五、要看哪些欄位

| 要回答 | 欄位 | 怎麼判讀 |
|---|---|---|
| 是誰 | `userIdentity.arn` | `assumed-role/<事故角色名>/<工作階段名>`：中間是事故角色名 = 攻擊手；最後一段通常是攻擊手在他們帳號的使用者名稱。是 `AccountFullAccessRole` 的話是自己組員 |
| | `userIdentity.accessKeyId` | 切換角色拿到的臨時金鑰（`ASIA…`），用來對到 `AssumeRole` |
| 哪一組 | `AssumeRole` 的 `userIdentity.accountId` | 攻擊手原本的帳號 ID |
| 幾點 | `eventTime` | UTC，**加 8 小時**是台灣時間 |
| 從哪台機器 | `sourceIPAddress` | 攻擊手電腦的對外 IP（從 CloudShell 做的話是 AWS 的 IP） |
| | `userAgent` | 用什麼操作：瀏覽器主控台、CLI、CloudShell |
| 做了什麼 | `eventName`＋`requestParameters` | 操作名稱，以及動到哪台主機、哪條規則、哪個檔案 |

CloudTrail 看不到電腦名稱，「從哪台機器」的證據就是 `sourceIPAddress`＋`userAgent`。

## 六、在哪裡輸入

### A. Logs Insights（所有查詢都在這裡執行）

1. 確認右上角區域是**亞太區域（雪梨）**。
2. 上方搜尋 **CloudWatch** → 左側「**日誌**」→「**Logs Insights**」（新版介面可能叫「**日誌分析**」）。
3. 查詢語言選 **Logs Insights QL**（如果畫面上有 QL／SQL／PPL 的選項）。
4. 「**日誌群組**」欄位：
   - 按 ✕ 清掉原本選的群組
   - 輸入 `/luanti/` 再點選要查的群組，**只選一個**（看本檔每段查詢上面寫的是哪個）
   - 沒選群組時，查詢第一行會變成 `logGroups(namePrefix: [])`，會查到所有群組，結果容易混在一起
5. 右上角時間範圍：比賽中選「**1h**」，比賽後整理選「**1d**」；或按「**自訂**」選開始和結束時間。
6. 時區下拉選單改成「**本地時區**」，圖上的時間就是台灣時間（`eventTime` 欄位本身仍是 UTC）。
7. 把查詢貼進下方的查詢框，**取代**原本的內容。畫面自動帶出的 `SOURCE …` 那一行不用刪，留在最上面就好。
8. 把查詢裡的 `<事故角色名>` 換成 R7 給的名稱（**尖括號也要刪掉**）。
9. 按「**執行**」（或 Ctrl＋Enter）。
10. 看結果：
    - 欄位太窄看不完：拖拉欄位標題的邊線拉寬
    - 看完整紀錄：點那一列最左邊的 `>` 展開
11. 查不到時：
    - CloudTrail 紀錄進 Logs 要等 **5～10 分鐘**，等一下再按「執行」
    - 把時間範圍放寬
    - 確認日誌群組選對

**存起來，比賽時直接點：**
1. 查詢貼好、測試能跑之後，按上方「**已儲存的查詢**」旁邊的下拉箭頭 →「**儲存**」（或「另存新檔」）。
2. 名稱照本檔的建議，例如 `R6-E3`，資料夾可以填 `R6`。
3. 下次按「**已儲存的查詢**」→ 點名稱就會帶出查詢和日誌群組，再確認時間範圍、按「執行」。

### B. CloudTrail 事件歷史記錄（E1～E3 的快速查）

不用等 Logs，但**只有管理事件**（E4 查不到），而且只顯示目前區域。

1. 上方搜尋 **CloudTrail** → 左側「**事件歷史記錄**」（Event history）。
2. 確認右上角區域是**雪梨**。
3. 篩選列左邊的下拉選單選「**事件名稱**」，右邊輸入框填事件名稱（例如 `RevokeSecurityGroupIngress`），按 Enter。
4. 右上角時間範圍選最近 1 小時，或自訂。
5. 清單會顯示「事件時間」「使用者名稱」「事件來源」。點**事件名稱**進入詳細頁。
6. 往下捲到「**事件紀錄**」（Event record），就是完整 JSON，照「五、要看哪些欄位」找 `userIdentity`、`sourceIPAddress`、`userAgent`、`requestParameters`。
7. 查 `AssumeRole` 時，事件可能記在**美國東部（維吉尼亞北部）**：右上角區域切過去再查。Logs Insights 不用切，追蹤是多區域，都會進 `/luanti/cloudtrail`。

## 七、每個事故通用的檢查步驟

1. 收到告警或通知 → **記下時間** → 告訴 R1「我在查 Ex」。
2. E1～E3：先用事件歷史記錄快速查，截圖回報。
3. 5～10 分鐘後，在 Logs Insights 執行對應的查詢，補完整證據。
4. `userIdentity.arn` 有事故角色名 → 是攻擊手。
5. 拿 `userIdentity.accessKeyId` 執行「九、R6-ASSUME」查詢，追到是哪一組。
6. 照「十一、記錄格式」寫下來並截圖。
7. 回報 R1，並通知負責恢復的人。

## 八、各事故的查詢（日誌群組：`/luanti/cloudtrail`）

### R6-ALL 攻擊手做過的所有修改（比賽後整理時間線）

事件歷史記錄的快速查：篩選「使用者名稱」，填攻擊手的工作階段名稱。

```
fields eventTime, eventName, eventSource, sourceIPAddress, userAgent, userIdentity.arn, userIdentity.accessKeyId
| filter userIdentity.arn like /<事故角色名>/
| filter eventName not like /^(Describe|Get|List|Lookup)/
| sort @timestamp asc
```

結果照時間由舊到新，一筆就是攻擊手的一個動作。

### R6-E1 伺服器掛了（停機）

事件歷史記錄的快速查：事件名稱填 `StopInstances`。

```
fields eventTime, userIdentity.arn, sourceIPAddress, userAgent, eventName, requestParameters.instancesSet.items.0.instanceId
| filter eventName in ["StopInstances", "StartInstances", "RebootInstances"]
| sort @timestamp desc
```

- 攻擊：`StopInstances`，主機 `i-0fab2a79f150bfade`
- 恢復：R2 開機的 `StartInstances` 時間

### R6-E2 記憶體爆了（Run Command）

事件歷史記錄的快速查：事件名稱填 `SendCommand`。

```
fields eventTime, userIdentity.arn, sourceIPAddress, userAgent, eventName, requestParameters.documentName, requestParameters.instanceIds.0
| filter eventSource = "ssm.amazonaws.com" and eventName in ["SendCommand", "CancelCommand"]
| sort @timestamp desc
```

- 攻擊：`SendCommand`，`documentName` 是老師準備的記憶體壓力文件
- 處理：R2 取消命令的 `CancelCommand` 時間

### R6-E3 防火牆規則被改

事件歷史記錄的快速查：事件名稱填 `RevokeSecurityGroupIngress`，找不到再填 `ModifySecurityGroupRules`。

```
fields eventTime, userIdentity.arn, sourceIPAddress, userAgent, eventName, requestParameters.groupId
| filter eventName like /SecurityGroup/ and eventName not like /^Describe/
| sort @timestamp desc
```

- 攻擊：`RevokeSecurityGroupIngress` 或 `ModifySecurityGroupRules`；展開看 `requestParameters` 的連接埠和協定（應該是 UDP 30000）
- 恢復：R3 加回規則的 `AuthorizeSecurityGroupIngress` 時間

### R6-E4 備份被刪

只能用 Logs Insights。

```
fields eventTime, userIdentity.arn, sourceIPAddress, userAgent, eventName, resources.0.ARN, requestParameters.key
| filter eventSource = "s3.amazonaws.com" and eventName in ["DeleteObject", "DeleteObjects"]
| sort @timestamp desc
```

- 被刪的檔案看 `resources.0.ARN` 結尾（主控台刪除走 `DeleteObjects`，`requestParameters.key` 會是空的）
- 查到後立刻把檔名告訴 R4，用「顯示版本」刪掉刪除標記救回

## 九、R6-ASSUME 追到是哪一組

攻擊手每次「切換角色」進來都會留下一筆 `AssumeRole`，記的是他**原本**的身分。

```
fields eventTime, userIdentity.type, userIdentity.accountId, userIdentity.principalId, requestParameters.roleSessionName, requestParameters.roleArn, responseElements.credentials.accessKeyId, sourceIPAddress, userAgent
| filter eventName = "AssumeRole" and requestParameters.roleArn like /<事故角色名>/
| sort @timestamp desc
```

對應方式：
1. 從事故的查詢結果抄下 `userIdentity.accessKeyId`（例如 `ASIA…XYZ`）。
2. 在這裡找 `responseElements.credentials.accessKeyId` 一樣的那一筆。
3. 那一筆的：
   - `userIdentity.accountId` = 攻擊組帳號，和 R7 給的帳號 ID 對照
   - `roleSessionName` = 攻擊手的使用者名稱
   - `sourceIPAddress` = 切換角色時的 IP
4. `AssumeRole` 時間會早於攻擊動作，IP 通常相同，這樣「誰、從哪裡」就完整了。

## 十、遊戲 log 的查詢（日誌群組：`/luanti/server`）

### R6-T16 玩家進出紀錄（T16 驗收、確認 log 有進來）

```
fields @timestamp, @logStream, @message
| filter @message like /joins game|leaves game|times out/
| sort @timestamp desc
| limit 20
```

### R6-PLAYER 某位玩家幾點進來、從哪個 IP（客訴、E5 找 IP）

```
fields @timestamp, @message
| filter @message like /joins game/ and @message like /<玩家名稱>/
| parse @message /: (?<player>\S+) \[(?<ip>[^\]]+)\] joins game/
| sort @timestamp desc
```

### R6-E5 惡意玩家拆房子

Luanti 會把挖掘方塊記成 `<玩家> digs <方塊> at (x,y,z)`。**比賽前先自己進遊戲挖一個方塊，確認查得到 `digs`。**

```
fields @timestamp, @message
| filter @message like /digs/
| parse @message /: (?<player>\S+) digs (?<node>\S+) at (?<pos>\(.+\))/
| stats count(*) as dig_count, min(@timestamp) as first_dig, max(@timestamp) as last_dig by player
| sort dig_count desc
```

- 挖掘數特別多的就是拆房子的人；`first_dig` 是開始拆的時間，R4 要還原到**比這更早**的備份
- 這位玩家的 IP：用 `R6-PLAYER`，把 `<玩家名稱>` 換成他的名字

### R6-E6 一群人來鬧場

```
fields @timestamp, @message
| filter @message like /joins game/
| parse @message /\[(?<ip>[^\]]+)\] joins game/
| stats count(*) as join_count, min(@timestamp) as first_join, max(@timestamp) as last_join by ip
| sort join_count desc
```

- 加入次數特別多的 IP 就是鬧場來源，交給 R3 用 NACL 封鎖
- R3 會用 VPC Flow Logs 查，兩邊的 IP 互相對照

## 十一、記錄格式

每查完一個事故，照這個格式寫，交給 R1 放進事後報告的「查到的證據」：

```
E3 防火牆規則被改
- 是誰：assumed-role/<事故角色名>/<攻擊手使用者>，來源帳號尾碼 1234（AssumeRole 對應 accessKeyId ASIA…XYZ）
- 幾點：攻擊 10:41:52、恢復 10:49:10（台灣時間）
- 從哪台機器：IP 1.2.3.4，主控台（瀏覽器）
- 做了什麼：RevokeSecurityGroupIngress，sg-… 的 UDP 30000 傳入規則
- 截圖：E3_20261224-1043_S06.png、E3_20261224-1043_S06_assumerole.png
```

- 計分表「查出是誰」填「是」，時間交給 R1
- 截圖前遮掉完整帳號 ID（只留尾碼）、桶名、真實姓名
- 在 `docs/R6_紀錄稽核工程師紀錄.md` 新增一則

## 十二、比賽前檢查清單

- [ ] 從 R7 拿到事故角色名稱、上一組帳號 ID，替換到查詢裡
- [ ] Logs Insights 存好 `R6-ALL`、`R6-E1`～`R6-E6`、`R6-ASSUME`、`R6-T16`、`R6-PLAYER`
- [ ] 每段查詢至少執行過一次，沒有語法錯誤
- [ ] 自己進遊戲挖一個方塊，`R6-E5` 查得到 `digs`
- [ ] `luanti-sg-changed`、`luanti-backup-deleted` 都是「好」、動作「已啟用」
- [ ] 開好兩個分頁：Logs Insights、CloudTrail 事件歷史記錄
- [ ] 照「十三、演練（檢驗流程）」用 `r6-test-sg`、`r6-test.txt` 演練 E3、E4 一次並計時

## 十三、演練（檢驗流程）

用測試資源走一次 E3、E4，確認告警、查詢、恢復都正常，並量出比賽時大概要幾分鐘。比賽前、改過設定後、或懷疑哪裡壞掉時都照這裡做；這也是 T18、T19 的重新測試。

**不要動真正的遊戲安全群組和 `backups/worlds/` 裡的存檔。** 演練時操作的人是自己，`userIdentity.arn` 會是 `AccountFullAccessRole`，屬正常；`R6-ASSUME` 要等上一組試切換角色時才練得到。

### 準備（約 10 分鐘）

1. 記錄表（台灣時間）：

   | 項目 | E3 | E4 |
   |---|---|---|
   | T0 動手（模擬攻擊） | | |
   | T1 收到告警信 | | |
   | T2 事件歷史記錄查到 | | （E4 查不到） |
   | T3 Logs Insights 查到 | | |
   | T4 恢復完成 | | |
   | 查到的是誰／IP／工具 | | |

2. CloudWatch → 警示 → `luanti-sg-changed`、`luanti-backup-deleted`：都是「好」、動作「已啟用」。
3. SNS → 訂閱：自己的信箱在 `luanti-alarms` 是「已確認」。
4. 開兩個分頁（輸入方式見「六、在哪裡輸入」）：
   - 分頁 A：Logs Insights，日誌群組**只選** `/luanti/cloudtrail`，範圍「1h」，時區「本地時區」
   - 分頁 B：CloudTrail → 事件歷史記錄
5. 確認已儲存 `R6-E3`、`R6-E4`。從「已儲存的查詢」叫出來後，再看一次日誌群組只有 `/luanti/cloudtrail`（畫面寫「已針對 4 個日誌群組執行查詢」就是選多了）。

### E3 演練：防火牆規則被改

**1. 佈置（不計時）**
1. EC2 → 安全群組 → 建立安全群組：名稱、描述填 `r6-test-sg`，VPC 預設，傳入規則新增「自訂 UDP、30000、我的 IP」→ 建立。
   - 已經有 `r6-test-sg` 的話直接用，確認它有這條規則。
2. 佈置會觸發告警。到 `luanti-sg-changed` →「歷史記錄」，等它「好 → 警示中 → 好」（約 10～15 分鐘），**回到「好」才開始**，不然量不到 T1。

**2. 模擬攻擊（開始計時）**
1. `r6-test-sg` →「傳入規則」→「編輯傳入規則」→ 刪除 UDP 30000 那條 →「儲存規則」。
2. 按下儲存的時間記為 **T0**。

**3. 快速查（分頁 B）**
1. 篩選「事件名稱」= `RevokeSecurityGroupIngress`，每 1～2 分鐘按重新整理。
2. 出現新的一筆，群組是 `r6-test-sg` 的 ID → 記為 **T2**。
3. 點進去看「事件紀錄」：`eventTime`（加 8 小時，應接近 T0）、`userIdentity.arn`、`sourceIPAddress`、`userAgent`、`requestParameters`（UDP 30000）→ 截圖。
4. 收到 `luanti-sg-changed` 告警信 → 記為 **T1**，截圖信件時間。

**4. 補完整證據（分頁 A）**
1. 「已儲存的查詢」→ `R6-E3` →「執行」，查不到就每 2 分鐘再執行。
2. 出現 `RevokeSecurityGroupIngress` → 記為 **T3**，點 `>` 展開 → 截圖。

**5. 模擬恢復（當 R3）**
1. 把 UDP 30000、我的 IP 加回 `r6-test-sg` → 儲存 → 記為 **T4**。
2. 5～10 分鐘後再執行 `R6-E3`，要多一筆 `AuthorizeSecurityGroupIngress`。

**通過條件**
- 事件歷史記錄和 `R6-E3` 都查得到 `RevokeSecurityGroupIngress`，看得到是誰、幾點、IP、工具、哪條規則
- `luanti-sg-changed` 歷史記錄有「好 → 警示中」，信箱收到告警信
- 恢復後查得到 `AuthorizeSecurityGroupIngress`

**6. 清理**
- 告警回到「好」後，EC2 → 安全群組 → 勾選 `r6-test-sg` →「動作 → 刪除安全群組」（會再響一次，屬正常）。要留著下次演練也可以，不會掛在任何主機上。

### E4 演練：備份被刪

**1. 佈置（不計時）**
1. 電腦上建一個 `r6-test.txt`（內容隨意）。
2. S3 → 備份桶 → **停在桶的最上層**（不要進 `backups/`）→「上傳」→ 加入 `r6-test.txt` →「上傳」。

**2. 模擬攻擊（開始計時）**
1. 勾選 `r6-test.txt`（只勾這個）→「刪除」→ 照提示輸入 `delete` →「刪除物件」。
2. 按下刪除的時間記為 **T0**。
3. 收到 `luanti-backup-deleted` 告警信 → 記為 **T1**，截圖信件時間。

**3. 查證（只能用分頁 A）**
1. 「已儲存的查詢」→ `R6-E4` →「執行」，每 2 分鐘執行一次。
2. 出現 `DeleteObject`／`DeleteObjects` → 記為 **T3**。
3. 記下 `eventTime`（加 8 小時）、`userIdentity.arn`、`sourceIPAddress`、`userAgent`、`resources.0.ARN` 結尾（應該是 `r6-test.txt`，欄位太窄就拉寬）→ 截圖。

**4. 模擬恢復（當 R4）**
1. 桶的最上層打開「顯示版本」，`r6-test.txt` 會有兩列：原本的檔案、類型是「刪除標記」的那列。
2. **只勾「刪除標記」** →「刪除」→ 照提示輸入 `永久刪除`（或 `permanently delete`）→ 確認。
3. 關掉「顯示版本」，`r6-test.txt` 回來了 → 記為 **T4**。

**通過條件**
- `R6-E4` 查得到刪除，`resources.0.ARN` 看得到 `r6-test.txt`，以及是誰、幾點、IP、工具
- 刪掉刪除標記後檔案回來（證明 E4 救得回來）
- `luanti-backup-deleted` 歷史記錄有「好 → 警示中」，信箱收到告警信

**5. 清理**
- 「顯示版本」→ 勾選 `r6-test.txt` 剩下的所有版本 → 刪除 → 輸入 `永久刪除`。
- 關掉「顯示版本」，確認最上層沒有 `r6-test.txt`，`backups/` 裡的存檔都還在。
- 刪除標記和清理版本也是刪除，`luanti-backup-deleted` 會再響，屬正常。

### 算時間、交給 R1

| 指標 | 算法 | 用途 |
|---|---|---|
| E3 發現時間 | T1 − T0 | 告警要多久才響 |
| E3 快速查證 | T2 − T0 | 比賽時最快多久能回報「是誰」 |
| E3 完整證據 | T3 − T0 | Logs Insights 的延遲 |
| E4 發現時間 | T1 − T0 | 備份被刪多久才收到信 |
| E4 查證時間 | T3 − T0 | 大概多久能給 R4 檔名 |

把這幾個數字告訴 R1，並在 `docs/R6_紀錄稽核工程師紀錄.md` 新增一則：

```
### 12/24 00:30 E3、E4 演練（r6-test-sg、r6-test.txt）
- E3：T0 刪規則 → T2 事件歷史記錄查到 → T1 告警信 → T3 R6-E3 查到 → T4 加回規則
- E3 查到：AccountFullAccessRole、IP、主控台、sg-… 的 UDP 30000
- E4：T0 刪 r6-test.txt → T3 R6-E4 查到 → T4 移除刪除標記救回
- 結論：E3 告警約 X 分鐘、事件歷史記錄約 X 分鐘；E4 約 X 分鐘
- 清理：r6-test-sg、r6-test.txt 所有版本
- 截圖：E3_drill_YYYYMMDD-HHMM_S06.png、E4_drill_YYYYMMDD-HHMM_S06.png
```

