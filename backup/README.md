# backup

R4 儲存與備份工程師放的東西：

- 備份存檔到 S3 的腳本
- S3 生命週期規則
- EBS 快照的設定

## R4 交付（T07～T11）

區域：`ap-southeast-2`；Team：`Token_running_Out`；Project：`luanti-warmup`。

| 檔案 | 用途 |
|---|---|
| `luanti-r4-backup.sh` | 正常停止遊戲、壓縮 `/data/luanti`、復原服務、上傳 S3 |
| `cron-backup.txt` | root crontab 範例（UTC 20:00＝台灣隔日 04:00） |
| `iam-backup-policy.json` | EC2 備份寫入最小權限範例 |
| `restore-check.py` | 在獨立還原目錄檢查 SQLite 完整性 |
| `dlm-config.json` | DLM PolicyDetails 設定範例 |
| `s3-lifecycle.json` | 備份物件生命週期規則 |
| `generate-media.py` | 產生 SHA-1 命名素材與 `index.mth` |
| `remote-media-policy.json` | Media Bucket HTTPS 匿名唯讀政策範例 |
| `remote-media.conf` | Luanti 伺服器設定片段 |

實作紀錄見 `../docs/R4_儲存與備份工程師紀錄.md`。本目錄是經公開化處理的重現範例，與主機上的原始檔案不一定逐字相同；請先替換佔位符，不要直接覆蓋生產設定。實際 Bucket 名稱、資源 ID 由 R4 私下提供。

### T07／T08：備份與還原

1. 確認 EC2 綁定 `luanti-ec2-role` 並安裝 AWS CLI v2。`sudo aws sts get-caller-identity` 應為指定角色；不要建立 Access Key。
2. 權限負責人以自己的管理身分套用 `iam-backup-policy.json`（將 `<BACKUP_BUCKET>` 改成實際名稱）。只授權 `backups/*` 的 PutObject；其他政策或資源政策仍需另行審查。保留 SSM／CloudWatch 權限。
3. Backup Bucket 應保持私有、啟用 Versioning、使用 SSE-S3；標籤依團隊規範。
4. 維護時段得到 R2 同意後，安裝腳本：`sudo install -m 700 luanti-r4-backup.sh /usr/local/sbin/luanti-r4-backup.sh`。執行 `sudo bash -n /usr/local/sbin/luanti-r4-backup.sh`，以 `sudo env BACKUP_BUCKET=<實際名稱> /usr/local/sbin/luanti-r4-backup.sh` 手動測試。此公開範例需要 BACKUP_BUCKET 參數，現場版本已設定實際名稱。
5. 確認 Docker Up、Luanti 可連線、S3 出現備份，再按 `cron-backup.txt` 設定 root crontab。若已有 R4 排程，應修改既有項目而非重複新增。主機維持 UTC。
6. 使用具備 GetObject 的授權人員在 CloudShell 的獨立目錄下載備份：`aws s3 cp s3://<BACKUP_BUCKET>/backups/worlds/<檔名> . --region ap-southeast-2`，執行 `gzip -t <檔名>`、`tar -xzf <檔名>`（只解壓自己信任的備份），然後 `python3 restore-check.py luanti/worlds/world`。腳本須先從 repo 取得，或使用完整路徑。請勿覆蓋正式世界。測試目錄包含敏感存檔，不得提交或分享；驗收後依團隊清理程序移除。

### T09／T11：Snapshot 與 Lifecycle

- 在 `/data` 對應的 20 GiB EBS Volume 加上 `Backup=luanti-data-r4`（大小寫一致）。只指定資料磁碟，不指定整個 EC2 或共用 Team 標籤。
- DLM 使用 EBS snapshot policy / Volume、專用執行角色、每日 UTC 21:00、保留最近 3 份、複製來源標籤；不啟用跨區複製、FSR、Archive。`dlm-config.json` 為 PolicyDetails；實際建立時需另指定 IAM execution role 及 ENABLED 狀態。一般快照不是應用程式一致性備份。
- `s3-lifecycle.json` 僅適用 Backup Bucket：`backups/worlds/`、目前與歷史版本滿 30 天轉 Standard-IA，不設定 Expiration。無物件標籤篩選；維持預設 128 KB 轉換門檻。套用前先確認並保留同 bucket 其他現有規則（整份 Lifecycle API 更新會覆蓋設定）。轉換與 IA 取回均可能收費。

### T10：Remote Media

1. 使用同區域獨立 Media Bucket；Backup Bucket 始終私有。以已授權的 devtest 遊戲素材產生素材：`python3 generate-media.py /path/to/devtest /tmp/luanti-media`。不得蒐集 worlds、帳號資料庫、設定或玩家截圖。若素材有更新，應重新產生索引。
2. 查核素材來源及所有適用的授權、作者說明，保留原始授權與 attribution，不將素材本體提交 repo。使用授權上傳身分先 `aws s3 cp /tmp/luanti-media/ s3://<MEDIA_BUCKET>/media/ --recursive --exclude index.mth --region ap-southeast-2`，成功後再上傳 `index.mth`。
3. 經團隊同意後，僅於 Media Bucket 套用所附 HTTPS GetObject 範例。ACL 維持停用；只在該 Bucket 調整 public-policy 相關限制，若帳戶或組織限制阻擋，不得自行解除全帳戶保護。可改採 CloudFront＋私有 S3。公開素材可被任何網路訪客讀取，須注意授權、費用及清理。
4. `curl -I https://<MEDIA_BUCKET>.s3.ap-southeast-2.amazonaws.com/media/index.mth` 應為 200；下載一個索引內 SHA-1 對應物件並與 `sha1sum` 比對。
5. 跟 R2 協調維護時段，備份設定後只新增或修改 `remote_media`（見 `remote-media.conf`），實際路徑 `/data/luanti/main-config/minetest.conf`。保留其他設定與 URL 結尾斜線，`sudo docker restart -t 60 luanti`，確認 Docker 狀態和 log。無需新增 EC2 入站 443。
6. 5.18.1 客戶端以獨立無快取目錄及 verbose log 連線，確認 `Adding remote server`、`Requesting remote media file` 與對應的 `Loaded received media`；僅登入成功不足以證明 Remote Media 傳輸。

### 安全與驗收

- 不提交 AWS 憑證、帳號／資源 ID、遊戲備份、素材、含敏感資料的 log 或完整設定檔。
- 查 `sudo tail -n 30 /var/log/luanti-r4-backup.log`、S3 `backups/worlds/` 及 DLM Snapshot 狀態。先前手動備份與 SQLite 還原已驗證；首次排程與快照待 Day 2 確認。
- 專案結束後由團隊確認停用排程、DLM、公開素材存取和清理測試資源，避免持續費用。
