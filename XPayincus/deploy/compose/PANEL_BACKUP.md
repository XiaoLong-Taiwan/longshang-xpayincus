# 管理面板加密備份

管理端「面板備份」建立最近 7 份加密封存。內容包括 PostgreSQL `incudal` **整個資料庫**的 custom dump、部署 `.env`、Compose 必要 secrets（PostgreSQL、JWT、cookie、encryption、admin password）及面板 `certs/` 中權限為 600 的一般檔案。資料庫快照包含面板內所有資料表與使用者／客戶資料，例如帳號、訂單、餘額及設定；不是只備份管理員或設定。資料庫內的物件 key／URL 會被備份，但 S3、FTP、SFTP、WebDAV 等外部儲存中的實際檔案不會複製。備份不包括 `data/postgres` 原始目錄、Incus VM／容器磁碟、宿主檔案、Agent、ZFS 或 RFW 資料，也不改變網路 probe 或系統更新流程。

建立前要求已登入管理員以帳號電子郵件完成一次性二次驗證，再輸入至少 16 字元 passphrase；後端另限制每小時最多兩次建立請求，且同一程序同時只執行一份。下載必須是已登入管理員，並使用綁定該管理員、60 秒有效、一次性 token。passphrase 不寫入檔案、應用日誌或工作狀態，完成後清除可變 buffer；Node.js／瀏覽器字串記憶體無法保證即時覆寫。封裝使用 scrypt（N=32768,r=8,p=1）派生 AES-256-GCM 金鑰，gzip 壓縮後串流加密。GCM tag 用於偵測封裝遭竄改；忘記 passphrase 即無法解密。

`pg_dump` 以串流輸出至備份目錄的 0600 custom dump 暫存檔，再由 tar/gzip/AES-GCM 管線串流封裝；不將 dump、tar 或壓縮內容整體載入記憶體。磁碟峰值仍需容納一份未加密 dump 加一份最終封裝，且須預留 PostgreSQL 暫存空間。整個 backups 目錄設為 0700；成功或失敗都會刪除 dump 暫存。發佈採同一檔案系統原子 rename，失敗不保留不完整備份。保留策略在成功建立後清理至最新 7 份。操作人員仍應定期將加密封裝複製到獨立離線儲存。

API 僅接觸已指定的 secrets file、唯讀 `.env` 單檔掛載、面板 certs 目錄及專用 backups 目錄；不掛 Docker socket、不讀 PostgreSQL volume、不讀宿主任意路徑。啟動時由 root 將 secrets 與 `.env` 複製至容器內 `/run/incudal-backup`，目錄 0700、檔案 0600 並交給 node；備份讀取此啟動快照，變更部署憑證後須重建 API 容器。原唯讀掛載不修改權限或擁有者。封裝內 `.env` 與 secrets 含有可重用憑證，雖有 passphrase 加密仍應視為高度敏感資料。API image 從 PGDG 安裝 `postgresql-client-16`，建置時檢查 `pg_dump` 主版本為 16，並使用 GNU tar。下載回應使用 `no-store`，伺服器封存檔以 0600 建立。

## 離線驗證與還原演練

面板建立與下載備份。驗證、解包與還原演練都在可信的離線 Linux 主機執行，不需將備份或 passphrase 上傳至任何網站。請使用專用的非 root 帳號、加密磁碟及不含正式憑證的隔離環境。PostgreSQL 還原會執行 dump 內的 SQL，請只演練來源可信的備份。

舊版建立的小型備份可能只包含加密後的空壓縮串流。請先驗證既有備份，特別是檔案大小異常小的封存。若密碼正確但封裝驗證失敗，請保留其他副本，在更新後重新建立備份並演練。空封存沒有可還原的資料。

1. 取得同版本 GitHub Release 的 `xpb.py` 與 `SHA256SUMS`，或使用已驗證 Dashboard 來源包內的 `XPayincus/deploy/compose/xpb.py`。最小 Compose 安裝包保持舊版更新相容性，工具另行交付。
2. 準備 Python 3.9 以上及 `cryptography`（Debian／Ubuntu 套件 `python3-cryptography`）。演練另需 PostgreSQL 16 以上的本機伺服器與用戶端執行檔，建議與來源資料庫同一主版本。無須啟動既有 PostgreSQL 服務。工具優先使用 PATH 中的 `postgres` 所在目錄，另可自動尋找 `/usr/lib/postgresql/<版本>/bin`。
3. 在有足夠空間的加密磁碟執行。驗證會暫存解密後的壓縮封存。解包另需容納全部檔案，演練另需 dump、全新資料庫與 WAL。可設定 `TMPDIR` 指向現有且可寫的私有目錄。解包暫存於目的地的上層目錄。

若單獨下載工具，請在放置 `SHA256SUMS` 和 `xpb.py` 的目錄核對檔案。校驗值來自同一個 Release，請另行確認來源可信。

```bash
awk '$2 == "xpb.py" {print}' SHA256SUMS | sha256sum --check --strict -
```

將以下 `backup.xpb` 換成已下載的檔案。每次執行都會提示輸入 passphrase，輸入時不回顯。自動化可加 `--passphrase-stdin`，由安全管線提供一行 UTF-8 文字。勿將 passphrase 放入命令列、環境變數、日誌或 shell 歷史。

```bash
python3 xpb.py verify backup.xpb
python3 xpb.py rehearse backup.xpb
python3 xpb.py extract backup.xpb ./recovered-panel
```

- `verify` 先驗證 XPB1 標頭及 AES-GCM tag，成功後才解壓並檢查 gzip、tar、必要檔案與 PostgreSQL custom dump 識別碼。它不會連接資料庫。確認 SQL 與資料是否可匯入請再執行 `rehearse`。
- `rehearse` 每次都以 `initdb` 建立獨立叢集，只在私有 Unix socket 接受本機連線，停用 TCP，不使用現有 `DATABASE_URL`、任何 `PG*` 連線設定或備份內的 `.env`。它以非超級使用者在單一交易還原，確認 `users`、`hosts` 及 `_prisma_migrations` 有已完成紀錄且沒有未處理的失敗遷移。結束時停止臨時伺服器，清除暫存資料庫及 dump。這項檢查不會執行新版 migration，也不會啟動面板、寄信、付款或呼叫 Agent。
- `extract` 驗證通過後才發布新目錄。目的地必須不存在，其上層必須是受信任且可寫的目錄。輸出目錄權限為 0700，檔案為 0600。檔案包含可重用的憑證，使用後請依組織的資料清理規範移除。

只接受一般檔案 `database.dump`、`.env`、五個指定的 `secrets/` 檔案及 `certs/` 直屬檔案。拒絕重複、路徑穿越、連結、特殊檔案與額外封裝內容。僅原生部署建立的備份可能不含 `.env`，確認來源後可在各命令加 `--native`，並另行復原原始環境設定。最多接受 4096 個檔案，dump 上限 128 GiB，其他檔案合計上限 64 MiB。若主機斷電或程序遭強制終止，應檢查隔離環境中的臨時程序與 `.xpb-*` 暫存目錄。刪除檔案無法保證實體媒體已抹除。

## 正式還原前

先比對目標版本的 migration 清單，於隔離環境驗證原 `encryption_key` 可解密資料、帳號可登入及憑證信任正常。正式切換前另留現況備份，停止既有寫入，核對部署目錄、原始 secrets、環境設定及憑證。確認後再依 Compose 操作手冊使用 `bash panel.sh import /absolute/path/database.dump --confirm-replace-incudal`。**此匯入會停止既有面板並覆寫資料庫**，上述三個離線命令都不會呼叫此操作。

Compose profile 的 TLS 憑證、Cloudflare Tunnel token 和宿主 Nginx 設定須另外保護與還原。
