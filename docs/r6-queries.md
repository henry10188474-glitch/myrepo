# R6 篩選器與查詢語法

R6 紀錄稽核工程師（T16～T19）用的設定和 Logs Insights 查詢。全部在雪梨 ap-southeast-2。

## Log 群組

| 群組 | 內容 | 誰送進來 |
|---|---|---|
| `/luanti/cloudtrail` | CloudTrail 管理事件＋備份桶寫入／刪除 | CloudTrail 追蹤 `luanti-trail` |
| `/luanti/server` | 遊戲 log（`/data/luanti/debug.txt`），串流名稱是執行個體 ID | R5 的 `cloudwatch-agent.json` |

查詢前，上方「日誌群組」只選表格裡指定的群組，時間範圍選到涵蓋事件的時間（建議 `1d`）。

## 指標篩選器

### `sg-changes`（T18，群組 `/luanti/cloudtrail`）

```
{ ($.eventName = AuthorizeSecurityGroupIngress) || ($.eventName = RevokeSecurityGroupIngress) || ($.eventName = AuthorizeSecurityGroupEgress) || ($.eventName = RevokeSecurityGroupEgress) || ($.eventName = ModifySecurityGroupRules) || ($.eventName = DeleteSecurityGroup) }
```

- 指標：`Luanti` / `SecurityGroupChanges`，值 1，預設 0，沒有維度
- 告警 `luanti-sg-changed`：總和、1 分鐘、≥ 1、1/1 個資料點，遺失資料視為良好，通知 `luanti-alarms`

### `player-joins`（T17，群組 `/luanti/server`）

```
"joins game"
```

- 指標：`Luanti` / `PlayerJoins`，值 1，預設 0，沒有維度
- 只計算篩選器建立之後的 log

## 查詢

### E3／T18 誰改了安全群組（`/luanti/cloudtrail`）

```
fields eventTime, userIdentity.arn, sourceIPAddress, eventName, requestParameters.groupId
| filter eventName like /SecurityGroup/ and eventName not like /^Describe/
| sort @timestamp desc
| limit 20
```

`userIdentity.arn` 是 `assumed-role/<事故角色名>/<使用者>` 時，就是攻擊手做的。

### E4／T19 誰刪了備份（`/luanti/cloudtrail`）

```
fields eventTime, userIdentity.arn, eventName, requestParameters.key, resources.0.ARN
| filter eventSource = "s3.amazonaws.com" and eventName like /Object/
| sort @timestamp desc
| limit 20
```

主控台刪除走批次刪除，檔名看 `resources.0.ARN`。查到後把檔名告訴 R4，用「顯示版本」刪掉刪除標記救回。

### T16 玩家進出紀錄（`/luanti/server`）

```
fields @timestamp, @logStream, @message
| filter @message like /joins game|leaves game|times out/
| sort @timestamp desc
| limit 20
```

### 客訴查詢：某位玩家幾點進來、從哪個 IP（`/luanti/server`）

```
fields @timestamp, @message
| filter @message like /joins game/ and @message like /<玩家名稱>/
| parse @message /: (?<player>\S+) \[(?<ip>[^\]]+)\] joins game/
| sort @timestamp desc
```
