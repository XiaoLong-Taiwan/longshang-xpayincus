# 統一發行

根層工作區包含 `XPayincus` 與 `XPayincus-Agent`，RFW／ZFS 實體來源分別位於 `XPayincus-Agent/components/rfw` 與 `XPayincus-Agent/components/zfs`。版本唯一來源為根 `VERSION`，本次發行目標為 `v1.0.51`，正式發布狀態與最新版本以 [GitHub Releases](https://github.com/XiaoLong-Taiwan/longshang-xpayincus/releases) 為準。格式必須為 canonical `vSemVer`：`vMAJOR.MINOR.PATCH[-prerelease][+build]`；核心數字與純數字預發行識別碼不得有前導零，識別碼不得為空，只接受 ASCII 英數與連字號。版本檔只允許單一版本及可選的一個 LF／CRLF 結尾，拒絕 BOM、空白或額外行。Compose 僅用於面板；Agent、RFW 與 ZFS 在宿主機執行，子目錄 workflow 僅供歷史參考。

GitHub Actions 必須從統一倉庫根層 checkout，面板、Agent 與 Agent 內兩個宿主元件須納入實際來源，不能只有 gitlink 或 submodule。Git 工作區是否已提交、推送及遠端 CI 是否成功，需另以當次紀錄確認，不應把文件中的工作區描述當作即時狀態。來源碼上傳不等於建立 GitHub Release，也不代表已部署。

## v1.0.51 發行目標

- 新增首頁目錄模板、產品地區旗標與實例 metadata，提升方案選擇與實例資訊辨識。
- 重整實例監控、主機狀態、任務中心、終端頁面與歷史讀數布局，改善窄螢幕與長列表操作。
- 擴充錢包、儲值、購買步驟與管理設定畫面，補上郵件模板、OAuth 設定與系統配置的整合流程。
- 統一導覽、側邊欄、公開頁首與管理端入口，並補強 Agent monitoring stream 與 OAuth provider 測試守門。
- 本版沒有新增資料庫 migration。Compose、Agent、RFW、ZFS builder 與 OTA 版本同步至 v1.0.51。

## v1.0.50 發行目標

- 修正登入、管理端登入與二階段驗證恢復流程，加入速率限制、郵件驗證語系與安全狀態處理。
- 新增受保護的管理員二階段驗證救援命令，面板更新前會預先確認 API 映像，降低救援流程中斷風險。
- 統一頭像與徽章圖片為 8px 圓角，延續整體面板介面規範。
- 補強付款、儲值、主機操作與管理 API 的錯誤處理及測試守門。
- 本版沒有新增資料庫 migration。Compose、Agent、RFW、ZFS builder 與 OTA 版本同步至 v1.0.50。

## v1.0.49 發行目標

- 將公開首頁、登入、使用者面板與管理端統一為 Lshng 淺色與深色主題，加入語言、主題、通知、個人資料與導覽偏好。
- 更新商品、地區、映像、方案、資源滑桿、錢包、訂單及帳務畫面，處理不完整資料、空值及窄螢幕狀態。
- 改善對話框尺寸、鍵盤導覽、焦點返回、降低動態效果與錯誤頁，並擴充 Chromium 介面測試及伺服器購買流程測試。
- 新增可手動觸發的面板雙架構建置流程。正式 Release 仍由統一 workflow 驗證 32 個附件及 API、Panel Web 的雙架構 Docker 映像。
- 本版沒有新增資料庫 migration。Compose、Agent、RFW、ZFS builder 與 OTA 版本同步至 v1.0.49。

## v1.0.48 發行目標

本版整合使用者端與管理端的介面改善。可依[104 項介面驗收對照](docs/ui-audit-v1.0.48.md)逐項查看修改與測試方式。

- 公開首頁依用途、地區與預算推薦現貨，市場可比較四個方案。缺貨通知在登入後回到原商品，由使用者確認訂閱。
- 手機、平板及桌機共用 8px 圓角與鍵盤操作規則。新增快速搜尋、分頁跳轉、離線及更新提示。管理端可選值班概覽。
- 使用者概覽顯示待辦、到期與目前資料時間。實例購買、電源操作、批量結果、終端、監控及備份還原增加核對步驟。
- 易支付可預覽送出的產品名稱。付款返回先查交易狀態，提款支援分頁及逐筆處理，訂單可連至對帳和日誌。
- 工單支援分頁選取實例及回覆定位。新增繁中操作說明、驗證與登入提醒郵件。條款保留原核准版本並提示語言回退。
- 系統設定分區儲存，離開前提醒未儲存內容。安裝 Agent、更新及備份頁區分執行目標與驗證結果。

本版無新增資料庫遷移，最低 OTA 更新器維持 v1.0.3。Compose 請在既有部署目錄確認備份及預檢結果後執行 `bash panel.sh update`。Agent、RFW 和 ZFS 留在宿主機。ZFS 交付建置器原始碼，需依主機核心版本建置。下載後請以 `SHA256SUMS` 核對產物。

## v1.0.47 發行目標

- 禮品卡採操作員時區設定到期時間，前端送出 UTC。呼叫建立 API 時，若指定期限必須附上 `Z` 或 `±HH:mm`。管理端支援批次查詢，雙端均支援分頁。500 張卡以單次批次寫入建立。
- 使用者訂單改由伺服器篩選、分頁與串流匯出全部符合條件的紀錄。錢包與訂單共用重新付款、取消、人工付款與查詢。新增付款通道時只列可收款類型，保留舊設定維護。
- 任務中心可按任務來源、類型、狀態、實例與請求 ID 查詢，區分待人工處理。管理端提供面板與 Agent 更新、備份狀態及實例列表入口。宿主機查詢失敗時標示舊資料時間。
- 版本查詢與安裝權限分開顯示。Compose 在部署目錄執行 `bash panel.sh update`。更新、備份、訂單與對帳補齊三語，共用 8px 介面、鍵盤焦點和分頁。
- 修復小型資料庫封存可能遺失資料的問題。請先驗證既有備份，若舊封存是空的，需從原資料庫重新備份。新增 [XPB 離線工具與隔離演練](XPayincus/deploy/compose/PANEL_BACKUP.md)，工具另附校驗檔，最小 Compose 包維持既有檔案清單。
- 本版無新增資料庫遷移，最低 OTA 更新器仍為 `v1.0.3`。

## v1.0.41 發行目標

- 改善手機版的實例購買步驟、實例詳情操作、主機資訊與宿主卡片，並將建立請求限制在最後確認步驟。
- 改善管理端帳務的窄螢幕篩選、儲值明細與固定表格排版。
- 同步套件、Agent、RFW／ZFS 與 Compose 版本。測試、建置與封裝由 GitHub Actions 執行。詳見 [v1.0.41 發行說明](XPayincus/docs-site/release-notes/v1.0.41.md)。

## v1.0.40 發行目標

- 移除託管上架申請入口與審核 API，保留既有已核准帳號的資格判定。公開上架及重新啟用公開套餐限管理員操作。
- 更新主機狀態、Agent 監控、實例詳情及終端介面，改善手機版的顯示與操作。
- 由 GitHub Actions 執行發行驗證、建置與封裝。

## v1.0.39 發行目標

- Agent 新增每 3 秒回報主機即時監控資料。客戶端「主機狀態」在頁面可見時每 3 秒更新，優先顯示即時取樣，缺少新鮮取樣時改用仍有效的心跳資料。
- 管理員可設定主機是否出現在客戶端「主機狀態」，並自訂顯示名稱與分類。客戶端可依分類篩選。
- 面板升級需套用 Prisma 遷移 `20261125000000_add_host_monitoring_settings`。既有主機的監控可見性預設開啟，自訂名稱與分類預設留空。
- 實例詳情的基本資訊保留即時指標，歷史趨勢圖、分時樣本與流量統計移至獨立的「歷史監控」分頁，並調整操作按鈕在窄螢幕上的排列。
- 同步 Agent、RFW／ZFS、Dashboard、Compose 映像標籤、OCI 標籤與套件版本。發行驗證、建置與封裝由 GitHub Actions 執行。詳見 [v1.0.39 發行說明](XPayincus/docs-site/release-notes/v1.0.39.md)。

## v1.0.38 發行目標

- 改善 Agent 監控取樣與實例識別，讓即時串流、快照與歷史資料對應到正確的實例，並在監控資料過期時清除畫面上的舊數值。
- 新增客戶端「主機狀態」頁，顯示自己實例所在主機的 CPU、記憶體、磁碟、Swap、網路收發速率與取樣時間，並支援依國家或地區及方案篩選。
- 從實例詳情直接開啟終端。手機版終端會隨螢幕鍵盤調整可視範圍，並將搜尋、匯出紀錄與重新連線等常用指令集中在操作選單。
- 將開機、關機、重啟、強制關機與強制重啟整合到實例電源選單。強制操作需再次確認。升級時需套用 `20261124000000_add_instance_task_power_force` 遷移，讓任務記錄保留所選的操作模式。
- 同步 Agent、RFW／ZFS、Dashboard、Compose 映像標籤、OCI 標籤與套件版本。發行驗證、建置與封裝由 GitHub Actions 執行。詳見 [v1.0.38 發行說明](XPayincus/docs-site/release-notes/v1.0.38.md)。

## v1.0.37 發行目標

- 新增管理員對非本人實例的受控重裝入口，並保留停止、轉移鎖、操作衝突、鏡像相容性與驗證碼等安全檢查。
- 新增已交付實例的 root 密碼變更流程，改善 journal 損壞時的隔離與監控資料恢復，並補強相關測試。
- 改善實例購買步驟、實例詳情操作、終端導覽與窄屏版面，讓手機操作與安全區間距更一致。
- 同步 Agent、RFW／ZFS、Dashboard、Compose image tags／OCI labels 與套件版本至 v1.0.37；測試、型別檢查、建置、封裝與產物均由 GitHub Actions 執行。
- 本次不執行生產部署或 OTA。詳見 [v1.0.37 發行說明](XPayincus/docs-site/release-notes/v1.0.37.md)。

## v1.0.36 發行目標

- 修正 Agent 即時監控 payload 的 schema，將監控間隔放在回應頂層，避免每個實例重複傳送。
- 改善 Console 行動版側邊導覽、內容捲動、安全區底部間距與公開站台標頭的窄屏排版及可及性狀態。
- 同步 Agent、RFW／ZFS、Dashboard、Compose image tags／OCI labels 與套件版本至 v1.0.36；測試、型別檢查、建置、封裝與產物均由 GitHub Actions 執行。
- 本次不執行生產部署或 OTA。詳見 [v1.0.36 發行說明](XPayincus/docs-site/release-notes/v1.0.36.md)。

## v1.0.35 發行目標

- 加入 Agent 即時監控傳送與獨立監控頻率設定，並以 Incus UUID 綁定實例監控資料，降低同名實例與改名造成的資料混淆。
- 強化即時監控快取、SSE 重連、七日歷史統計、實例交付／重試、root password 變更、網路探測與任務頁錯誤狀態；補強相關 Agent、Server 與 Client guard tests。
- 修正建立實例購買審查將已廢棄開通費計入餘額短缺的問題；後端仍以 VIP／AFF 價格仲裁結果作為實際扣款權威。
- 同步 Agent、RFW／ZFS、Dashboard、Compose image tags／OCI labels 與套件版本至 v1.0.35；測試、型別檢查、建置、封裝與產物均由 GitHub Actions 執行。
- 本次不執行生產部署或 OTA。詳見 [v1.0.35 發行說明](XPayincus/docs-site/release-notes/v1.0.35.md)。

## v1.0.34 發行目標

- 修正監控記憶體指標以 bytes／MB 呈現，統一七日 history query 的時間邊界，並改善 host verification error 的結構化診斷。
- 加入 trust refresh guard，避免信任刷新在不完整狀態下錯誤執行；補強相關 guard tests，覆蓋監控、history、驗證錯誤與信任刷新邊界。
- 同步 Agent、RFW／ZFS、Dashboard、Compose image tags／OCI labels 與套件版本至 v1.0.34；本次不執行生產部署或 OTA。詳見 [v1.0.34 發行說明](XPayincus/docs-site/release-notes/v1.0.34.md)。

## v1.0.33 發行目標

- 修正 Agent Incus 識別碼與面板實例記錄的監控對應，並保留沒有 performance 資料的已停止實例樣本。
- 讓可用主機查詢失敗後仍可重試，避免重複監控綁定，並在任務頁顯示結構化錯誤詳情與 Request ID。
- 防止 Agent heartbeat 自行標記面板驗證狀態，改善安裝時面板憑證設定檢查，並最佳化操作任務分頁計數。
- 同步 Agent、RFW／ZFS、Dashboard、Compose image tags／OCI labels 與套件版本至 v1.0.33；測試、型別檢查、建置、封裝與產物均由 GitHub Actions 執行。
- 本次不執行生產部署或 OTA。詳見 [v1.0.33 發行說明](XPayincus/docs-site/release-notes/v1.0.33.md)。

## v1.0.32 發行目標

- 延伸實例詳細資訊頁的即時監控，顯示 CPU／記憶體即時值、網路收發速率與七日趨勢，並改善離線與重連狀態呈現。
- 強化客戶實例購買步驟導覽的完成狀態與可及性，收窄建立實例頁面的動效樣式範圍，避免非互動卡片被錯誤套用。
- 統一 RFW crate／lockfile、Compose image tags 與 OCI labels 至 v1.0.32；測試、型別檢查、建置、封裝與產物均由 GitHub Actions 執行。
- 本次不執行生產部署或 OTA。詳見 [v1.0.32 發行說明](XPayincus/docs-site/release-notes/v1.0.32.md)。

## v1.0.31 發行目標

- 整合實例詳細資訊頁的即時監控、七日趨勢、SSH 映射埠與 IPv4／IPv6 位址顯示，並修正 NAT 與非 NAT 網路模式的位址判定。
- 更新前端監控守衛，確保監控資料、網路位址及路由元件整合維持一致；測試、型別檢查、建置、封裝與產物均由 GitHub Actions 執行。
- 本次不執行生產部署或 OTA。詳見 [v1.0.31 發行說明](XPayincus/docs-site/release-notes/v1.0.31.md)。

## v1.0.30 發行目標

- 新增客戶實例購買流程、SSE 即時監控、七日監控保留與網路收發速率指標。
- 新增結構化 provisioning 失敗資訊，改善托管上架申請介面，移除已停用 Mail 產品及其資料庫結構。
- 測試、型別檢查、建置、封裝與產物均由 GitHub Actions 執行；本次不執行生產部署或 OTA。

## v1.0.29 發行目標

- 修正建立實例頁面桌面版無法往下滾動的問題，讓表單內容使用受限高度的垂直捲動容器。
- 避免建立頁重複強制載入公開設定，縮短初始載入等待；購買審查與提交驗證流程維持不變。
- 測試、型別檢查、建置、封裝與產物均由 GitHub Actions 執行；本次不執行生產部署或 OTA。

## v1.0.28 發行目標

- 移除已停用的 Caddy／Proxy Sites API、前端介面、舊站點配額欄位與相關安裝模板，新增 forward-only migration 清理既有資料庫結構。
- 保留既有 Agent tunnel、Host 容量、套餐售罄判定、建立實例頁面與托管申請修正，並補上 source、schema、migration removal guards。
- 測試、型別檢查、建置、封裝與產物均由 GitHub Actions 執行；本次不執行生產部署或 OTA。詳見 [v1.0.28 發行說明](XPayincus/docs-site/release-notes/v1.0.28.md)。

## v1.0.27 發行目標

- 修正建立實例頁面的 desktop 滾動容器與一般模式翻譯命名空間，統一公開套餐的完整容量售罄判定。
- 修正托管上架申請頁面的主題背景與使用者／管理端側邊選單圖示，補上每台 Host 可自訂 CPU 可售配額的建立與更新入口。
- 修正 Agent 轉送 Caddy Admin API 時的 Host authority，改善 panel-trust HTTP 403 的操作診斷，並保留現有 HMAC、安裝狀態與信任驗證邊界。
- 測試、型別檢查、建置、封裝與產物均由 GitHub Actions 執行；本次不執行生產部署或 OTA。詳見 [v1.0.27 發行說明](XPayincus/docs-site/release-notes/v1.0.27.md)。

## v1.0.26 發行目標

- 統一 Dashboard／API、Agent、RFW／ZFS 產品版本來源、Compose image tags 與 OCI labels 至 `v1.0.26`；Agent-only host 改用 `agent://` 並經 WSS 管理；最低 updater 維持 v1.0.3。
- Host 設定可由 Agent 回報預填 NAT 位址與 `10000..65535` 連接埠範圍；HostInfo 移除 Agent history、monitoring 與 maintenance plan/action 面板。
- 保留 v1.0.25 及更早歷史。詳見 [v1.0.26 發行說明](XPayincus/docs-site/release-notes/v1.0.26.md)。

## v1.0.25 發行目標

- Caddy 安裝先確認初始 APT 更新成功，再安裝 Caddy 套件或設定服務回復陷阱，避免 repository 錯誤時改動服務狀態；新增 Caddy key 與 APT source 時明確設定可讀權限。
- Incus 安裝拒絕 symlink APT keyrings 目錄，以私有暫存目錄下載及轉換 Zabbly key、設定權限後原子替換；source 寫入、APT 更新或套件安裝失敗均停止並回傳失敗。
- 保留 v1.0.24 及更早歷史。詳見 [v1.0.25 發行說明](XPayincus/docs-site/release-notes/v1.0.25.md)。

## v1.0.24 發行目標

- 既有 Compose 部署檢查接受不同所有者 UID 與寫入模式，保留檔案結構、連結邊界與必要的 `.env` 檢查。
- 唯讀選項 `[10]` 可在設定不完整時檢查結構。執行部署操作前，請確認本機路徑與入口來源可信。詳見 [v1.0.24 發行說明](XPayincus/docs-site/release-notes/v1.0.24.md)。

## v1.0.23 發行目標

- Compose 面板管理選單新增 `[10] 唯讀檢查部署`，在 `.env` 缺少或為空時仍可診斷，不執行本機 `panel.sh`、不呼叫 Docker，也不建立檔案。
- 部署檢查逐段核對連結、所有者和寫入權限，不顯示 `.env` 內容；會啟動恢復作業的 `recover` 選項仍要求非空 `.env`。
- 同步版本與快速安裝文件；不改資料庫 schema、最低 updater 或資產契約。詳見 [v1.0.23 發行說明](XPayincus/docs-site/release-notes/v1.0.23.md)。

## v1.0.22 發行目標

- 同步全部產品版本來源、Compose tags／labels、現行版本文件與 release fixture 至 v1.0.22，保留 v1.0.21 歷史記錄、第三方依賴版本及最低 updater／發行資產契約。
- 將 hosting access application、註冊 SSH key 與 SSH route ID guards 接入根 CI。
- PostgreSQL 16 CI 驗證涵蓋空資料庫全量 migration，以及由 v1.0.21 tag migration 狀態升級至目前 schema。
- 未修改功能檔；本次未執行本機測試、型別檢查、建置或 migration，未提交、推送、建立 tag、發布、部署或 OTA。詳見 [v1.0.22 發行說明](XPayincus/docs-site/release-notes/v1.0.22.md)。

## v1.0.21 發行目標

- 整理工作區既有宿主／Caddy 驗證修正：已安裝宿主可重新驗證並保留維護狀態；Caddy 經 Agent WSS 驗證本機設定，區分隧道離線與本機 API 失敗，提供驗證並啟用入口。
- Dashboard／Compose 短入口轉交可信部署的 update、update-plan、doctor、recover 與 force-recreate，核對部署入口及祖先路徑權限；Agent 選單傳遞本機 binary 的可信 SHA256，統一設定路徑優先順序並檢查下載的 installer。
- 更新安裝、需求、容量規劃、同版修復、更新恢復及備份文件；維持單一 API／Node 程序及 Server／Agent WSS 相容性要求，不將來源樹能力視為已發布或已驗收。
- 同步三份 VERSION、四份 package.json、Go Agent 預設版本、RFW 三個自家 crate／Cargo.lock、Compose tags／labels、版本 fixture 與現行文件至 v1.0.21。保留 v1.0.20 歷史、第三方依賴及宿主資產釘選；最低 updater 維持 `v1.0.3`，完整契約維持 30 件資產與 16 筆 SHA256SUMS。
- 本次僅同步版本、編輯文件與靜態核對，保留既有功能修改；未執行測試、型別檢查、建置、封裝、提交、推送、建立 tag、發布或部署。CI 與真機驗收待後續確認，詳見 [v1.0.21 發行說明](XPayincus/docs-site/release-notes/v1.0.21.md)。

## v1.0.20 發行目標

- Caddy 安裝接受既有 `admin localhost:2019`，遷移至固定 `127.0.0.1:2019`，停止服務後備份並遷移 autosave，保留 API 管理的站點；驗證設定、listener、程序擁有者與 API 載入內容，失敗恢復原設定及服務狀態。
- Agent 主動建立出站 WSS 管理隧道，面板經固定本機 Incus socket／Caddy admin API 轉送管理請求，不直連宿主管理埠，斷線不回退直連。終端、檔案、備份與搬遷採有界串流；結果未知的寫入不自動重播。
- Server 與 Agent 須協調升級以支援相同 `http-*`／`ws-ack` frame，沒有舊 Agent 能力協商或自動降級。安排維護時段完成雙端更新，確認心跳、WSS 與實際操作；反向代理須支援 WebSocket Upgrade 與長連線，後端仍限單一 Node 程序。最低 updater 門檻不代表隧道協定相容。
- 容量取自已關聯 `instance_data` 儲存池，僅在既有 CPU／記憶體／儲存容量為零且回報有效時補入；心跳正規化 amd64／arm64 等 CPU 架構。管理端端口頁按協定及公開端口匹配 Incus proxy，呈現受管映射的 IPv4／IPv6 與實例類型，離線／讀取失敗標示 partial／unknown，不宣稱涵蓋全部宿主 listener。
- 同步三份 VERSION、四份 package.json、Go Agent 預設版本、RFW 自家 crate／Cargo.lock、Compose 標籤、版本 fixture 與現行文件至 v1.0.20。
- 最低 updater 維持 `v1.0.3`，保留歷史版本與第三方依賴。本次僅編輯與靜態核對，未執行本機測試、建置、提交、推送、發布或部署；測試案例待 GitHub Actions 執行。詳見 [v1.0.20 發行說明](XPayincus/docs-site/release-notes/v1.0.20.md)。

## v1.0.19 發行目標

- 同步三份 VERSION、四份 package.json、RFW 三個自家 crate 與 Cargo.lock、Go Agent 預設版本、Compose 映像／建置標籤及現行 fixture／文件至 v1.0.19。
- Compose 未完成更新與恢復提示提供經 shell 安全引用的部署絕對路徑，要求先選 `[0]` 退出數字選單，再於 shell 執行完整命令。前置重試限 `backupComplete=false` 且已修正原因；恢復啟動須有可驗證備份、目前為目標版本，並確認部署檔、secrets 與 schema 相容；保留 journal 與備份，不自動回滾 DB。
- Agent 一次性 TOKEN bootstrap 在消耗 TOKEN 前檢查面板憑證配對；嚴格解析 Agent 認證、憑證與宿主已安裝狀態。首次節點先安裝捷徑並匯入初始 trust，啟動後顯示「待驗證」；擁有者／管理員在面板驗證連線成功後再執行 `incudal --refresh-agent-trust`。已安裝節點仍使用 HMAC 刷新，認證錯誤不轉成首次安裝成功。
- 最低 updater 維持 `v1.0.3`，完整發行契約維持 30 件資產與 16 筆 SHA256SUMS；保留歷史、第三方版本、宿主資產釘選及既有功能修改。
- 本次僅編輯與靜態核對，未執行測試、型別檢查、建置或封裝，未暫存、提交、推送、建立 tag、發布、部署或 OTA，未重新查核遠端 Release。CI 與隔離真機驗收待後續確認；發行稿見 [v1.0.19 發行說明](XPayincus/docs-site/release-notes/v1.0.19.md)。

## v1.0.18 發行目標

- 同步三份 VERSION、四份 package.json、RFW 三個自家 crate 與 Cargo.lock、Go Agent 預設版本、Compose 映像／建置標籤及現行 fixture／文件至 v1.0.18。
- 現行最低 updater 記載修正為 `v1.0.3`，與現行 Agent／面板 manifest 產生器一致；保留歷史記錄中的原版本、第三方依賴與既有宿主資產釘選。
- 完整發行契約維持 30 件資產與 16 筆 SHA256SUMS；ZFS 仍交付 builder 原始碼，Go Agent 不直接載入宿主核心模組。
- 本次僅編輯版本與文件並靜態核對，保留工作區既有功能修改；未執行測試、型別檢查、建置或封裝，未暫存、提交、推送、建立 tag、發布、部署或 OTA，未重新查核遠端 Release。CI 與隔離真機驗收待後續確認；發行稿見 [v1.0.18 發行說明](XPayincus/docs-site/release-notes/v1.0.18.md)。

## v1.0.17 發行目標

- 信任刷新按階段提供固定錯誤訊息，HTTP 失敗只輸出狀態碼，不輸出原始 HTTP body、標頭、URL 或例外文字；API 日誌只記錄固定錯誤代碼、階段與 host ID，不記錄完整錯誤物件。
- Agent 安裝成功但信任刷新失敗時，明確提示目前狀態、雙向連線需求與 `incudal --refresh-agent-trust` 重試入口。保留 HMAC 回應驗證及連線成功後才移除舊信任的順序。
- 同步三份 VERSION、四份 package.json、RFW 自家 crate／Cargo.lock、Agent 預設版本、Compose 標籤及現行 fixture。保留完整 30 件資產與最低 updater `v0.0.3`，排除 `update.py` 既有工作區修改。
- 測試、型別檢查、建置與產物均由 GitHub Actions 執行；CI 成功後才建立 tag，未部署生產或執行 OTA。發行稿見 [v1.0.17 發行說明](XPayincus/docs-site/release-notes/v1.0.17.md)。

## v1.0.16 發行紀錄（已正式發布）

2026-11-14 查核正式 Release：非草稿、非預發行，發布於 `2026-11-13T17:57:04Z`，30 件資產；Release run `43473425342` 成功。以下保留當時修改範圍。

- Agent heartbeat body hash 改由 API 對收到的原始 JSON bytes 驗證，避免解析後重新序列化造成 Go 與 Node 的數字或 Unicode 表示差異。
- Fastify 僅在 heartbeat `preParsing` 階段保存原始 body，隨後照常交由 JSON parser 解析；其他 API 路由不改變。
- 本次測試、型別檢查、建置、產物與 Docker image 均由 GitHub Actions 執行；未執行生產部署或 OTA，v1.0.15 為回復參考版本。

## v1.0.15 發行目標

- 儲存池用途 `purpose` 納入資料庫更新，先確認儲存池已登記；未登記時回傳 404，更新時關聯已失效則報錯。僅變更用途或描述未變時不呼叫 Incus 更新；容量或描述有變更時才更新 Incus。
- Agent 監控查詢改用共用 HTTP client，沿用統一 API base URL、認證、refresh 與錯誤處理，保留查詢參數、AbortSignal 及 30 秒逾時。
- 宿主 `incudal`／`k` 捷徑改用統一倉庫的 `XPayincus/server/templates/install.sh` 路徑；HTTPS 下載至私人暫存檔，核對非空、shebang 與 Bash 語法後才原子替換快取。失敗保留舊快取但不自動執行，保留既有其他 `k` 命令，新增 `--install-shortcuts` 修復入口。
- 宿主資訊頁移除維護計畫目標／實例選擇、預檢與建立入口，以及相關額外資料請求；保留既有計畫列表及 review／takeover／rollback／resume／cleanup 操作。
- 同步三份 VERSION、四份 package.json、RFW 三個自家 crate 與 Cargo.lock、Go Agent 預設版本、Compose 映像／建置標籤及現行 fixture／文件。保留第三方依賴、歷史紀錄、既有宿主資產釘選、完整 30 件資產集合及最低 updater `v0.0.3`。
- 本次只編輯版本與文件並靜態核對差異，保留工作區既有功能修改；未執行測試、型別檢查、建置或封裝，未提交、推送、發布、部署或 OTA，未重新查核遠端 Release。CI 與隔離真機驗收待後續確認；發行稿見 [v1.0.15 發行說明](XPayincus/docs-site/release-notes/v1.0.15.md)。

## v1.0.14 歷史版本準備紀錄

以下保留當時準備與查核紀錄，不據此推定 v1.0.14 已發布或部署；原發行稿保持原樣。

- 安裝資訊將安裝指令、面板地址與 TOKEN 分欄顯示，各自提供複製與成功／失敗提示，Agent TOKEN 另顯示到期時間；安裝指令不嵌入 TOKEN。
- 重新取得資訊前、關閉安裝資訊、切換宿主、元件停用或卸載時清除前端 TOKEN 狀態，以請求世代避免過期回應重新填入；清除畫面狀態不代表撤銷已簽發 TOKEN，也不清除系統剪貼簿。
- 安裝入口先顯示摘要並確認，面板地址與隱藏 TOKEN 分開輸入；UUID 宿主初始化 TOKEN 與 `ait_` Agent TOKEN 依各自流程處理。新裝準備 Incus／ZFS 後安裝 Agent，新池預設 ZFS，沿用既有 pool、不轉換 driver；重裝保留既有 Agent 設定。宿主信任更新移至確認後，Agent 安裝完成後以既有憑證刷新信任。
- 安裝輸出改用步驟與可適應終端寬度的簡潔選單，支援無色輸出；容量輸入支援小數，區分十進位 GB 與二進位 GiB。舊含 TOKEN 的宿主腳本下載路由停用框架請求日誌；外部代理仍須遮蔽含 TOKEN 的 URL。
- 同步三份 VERSION、四份 package.json、RFW 三個自家 crate 與 Cargo.lock、Go Agent 預設版本、Compose 映像／建置標籤及現行 fixture／文件；保留第三方依賴、歷史紀錄及既有宿主資產釘選。完整資產集合維持 30 件，最低 updater 維持 `v0.0.3`。
- 2026-11-13 直接查核 [GitHub v1.0.13 Release](https://github.com/XiaoLong-Taiwan/longshang-xpayincus/releases/tag/v1.0.13)：`isDraft: false`、`isPrerelease: false`，發布時間為 `2026-11-12T16:51:03Z`。此證據確認正式發布，不代表本輪變更已驗收或部署，也未重新核驗該版資產與映像。
- 本次僅同步版本與文件並靜態核對差異，保留工作區既有功能修改；未執行測試、型別檢查、建置或封裝，未提交、推送、發布、部署或 OTA。CI 與隔離真機驗收待後續確認；發行稿見 [v1.0.14 發行說明](XPayincus/docs-site/release-notes/v1.0.14.md)。

## v1.0.13 歷史版本準備紀錄（已正式發布）

以下保留當時變更紀錄；正式發布狀態依 2026-11-13 查核的 GitHub Release 更新，原發行稿保持原樣。

- ZFS loop 預設大小依 `/var/lib/incus` 所在磁碟的剩餘空間動態計算：取一半後向下取整至 GiB，上限 10GiB；有效大小至少 1GiB，且不得超過剩餘空間的一半。
- 互動輸入格式錯誤、低於最小值或超出容量時重新提示，空白採用動態預設；輸入結束時停止。明確指定的無效 `INCUS_STORAGE_SIZE` 直接失敗，不進入互動重試。
- 自動選擇儲存 driver 且未指定大小時，若剩餘空間的一半不足 1GiB，改用 `dir`；明確指定 ZFS 或大小時則報錯，避免靜默切換。磁碟容量查詢失敗或資料無效時，在建立儲存池前停止。
- 同步三份 VERSION、四份 package.json、RFW 三個自家 crate 與 Cargo.lock、Go Agent 預設版本、Compose 映像／建置標籤及現行 fixture／文件；第三方依賴、歷史紀錄與既有宿主資產釘選保留。
- 完整資產集合維持 30 件，最低 updater 維持 `v0.0.3`。
- 發行稿見 [v1.0.13 發行說明](XPayincus/docs-site/release-notes/v1.0.13.md)。

## v1.0.12 歷史版本準備紀錄（已正式發布）

以下保留當時準備及驗證紀錄；正式發布狀態依維護者於 2026-11-13 提供的資訊更新，不改寫當時證據。

- 依維護者已核實的 GitHub v1.0.11 正式發布資訊（run `42940308896`）準備下一 patch v1.0.12；維護者已完成公開發行前審查與 receipt，並授權本輪版本同步。此資訊不代表 v1.0.12 已發布或部署。
- Agent schemaVersion 2 監控新增宿主／實例歷史、Linux PSI、實例排行與 RFW／ZFS 狀態事件；彙整提供 avg／min／max／count／coverage，累計計數器另計差值與 reset，缺值不視為零。後端最多保留 30 天，單一 Agent 樣本最多 8192 筆或 1536 KiB，元件事件最多 512 筆或 256 KiB；容量達限會提早截斷。補送窗口最多 8 天，仍受 Agent spool 保留期及容量限制；須持久保存兩端 state，API 仍限單一 Node 程序。
- 商品網路探測可保存瀏覽器 HTTPS 與人工提交的本機 TCP／ICMP 紀錄，核對使用者、商品／host 與核准目標綁定；結果一律 `verified: false`，人工提交須明確承認未驗證，不能當作 Agent 實測或 SLA 證據。HTTPS 為瀏覽器回應標頭耗時，非 TCP／ICMP RTT；Agent 沒有遠端探測任務協定。紀錄最多保留 30 天，每位 owner 最多 100 筆、全域最多 10000 筆，達限提早移除；須交付 `20261111050000_network_probe_records` migration。
- Compose 更新先固定官方 Release、核對 checksum／receipt 與部署身分，再保存部署檔及非空 DB dump，計算備份雜湊並將完成狀態寫入持久 journal，之後才切換工具與啟動。恢復啟動會核對備份路徑與 dump 雜湊；失敗保留備份，不自動回滾資料庫。運行中 dump 與 migration 之間仍可能有新寫入，設定、密鑰與憑證須另行離機備份。選單另提供只拉取映像、強制停止與同檔案系統部署搬移，搬移後外部路徑引用須人工更新。
- 同步三份 VERSION、四份 package.json、RFW 三個自家 crate 與 Cargo.lock、Go Agent 預設版本、Compose 映像／建置標籤及現行 fixture／文件。完整資產集合仍為 30 件，最低 updater 維持 `v0.0.3`；第三方依賴、歷史紀錄與既有宿主資產釘選保留。
- 本輪僅編輯與靜態差異核對，未執行本機測試、型別檢查、建置或封裝，未暫存、提交、推送、發布、部署或 OTA；v1.0.12 的 CI、Release 與隔離真機驗收證據仍須另行確認。

## v1.0.11 歷史版本準備紀錄（已正式發布）

以下保留當時準備及驗證紀錄；正式發布狀態依維護者提供的 GitHub run `42940308896` 更新，不改寫當時證據。

- 續作宿主操作工具：既有 ZFS source 資產交付 RFW 管理程式及宿主工具安裝器，獨立 timer 每分鐘原子發布 RFW／ZFS 唯讀狀態 JSON；Agent 安裝模板加入持久 state 目錄與私人權限。CI 接入 `test-compose-operations.py` 與原子 snapshot 測試，最小 Compose bundle 納入 `operations.py`。
- 本輪前後端新增持久化交付工作與事件、交付進度／重試、任務中心、購買草稿、到貨訂閱及 7／30 天續費預估。
- 新增節點維護計畫及受限 IPv4 NAT／共享 OVN 冷搬遷，保留來源副本並提供人工核實與回復流程；托管提款新增付款處理、憑證／參考號及失敗退款狀態。
- Agent 加入背景採集、離線歷史補送、持久化升級操作與健康確認；面板新增持久狀態及歷史查詢，宿主詳情顯示 RFW／ZFS 唯讀狀態。
- Compose 增加唯讀 doctor、遷移規劃、更新 preflight 與備份清單；新增工具沿用既有資產，完整集合仍為 30 件，Agent／面板 OTA manifest 與最低 updater 版本不變。
- 同步三份 VERSION、四份 package.json、RFW 三個自家 crate 與 Cargo.lock、Go Agent 預設版本、Compose 映像／建置標籤及現行 fixture／文件。第三方依賴、歷史紀錄與既有 RFW／ZFS 資產釘選保留。
- 2026-11-11 依維護者提供的 v1.0.10 正式發布狀態準備 v1.0.11，未另行查核遠端。新增功能與 migration 交付要求見 [v1.0.11 發行說明](XPayincus/docs-site/release-notes/v1.0.11.md)。本次僅編輯與靜態差異核對，未執行測試、型別檢查、建置、封裝、提交、推送、發布、部署或 OTA；CI 與真機驗收結果待後續確認。

## v1.0.10 歷史版本準備紀錄（已正式發布）

以下保留當時準備紀錄；正式發布狀態依維護者於 2026-11-11 提供的資訊更新，不改寫當時的查核與驗證證據。

- 新增獨立 Dashboard 短入口，支援 Compose 與原生 Panel 全新安裝；固定正式 Release 與同 tag 安裝器，先驗證 SHA256、封存路徑、連結及 root helpers，再交接原生安裝流程。
- Compose 選單保留啟動目錄、驗證既有部署結構與權限、要求信任確認，加入 Docker／Compose／daemon 前置檢查及保留資料的容器重建。
- Agent 短入口改善數字選單、必要指令提示及管線／process substitution 的終端與工作目錄行為。
- 修正宿主安裝退出碼 20 的上層交接，將新增 Dashboard／Compose 選單回歸測試接入 GitHub CI，保留安全守衛與完整 30 件資產契約。
- 2026-11-10 重新核對 GitHub 最新正式 Release 為 v1.0.9（2026-11-09T14:54:31Z）；本輪升為下一 patch v1.0.10。測試與建置僅由 GitHub 執行，結果以對應提交的 Actions 為準；不執行生產部署或 OTA，原生安裝及容器重建仍需隔離真機驗收。

## v1.0.9 歷史版本準備紀錄

- 整合 Dashboard／Agent 數字選單、Compose 設定精靈與最小部署 bundle；發行契約增加 bundle 與其 checksum，完整資產集合為 30 件。
- Agent 預設使用統一倉庫穩定 Release，支援指定版本 manifest、下載重試及已驗證快取來源提示；原生 Panel OTA 使用同倉庫 Release API 資產下載並標示失敗階段。
- 修正明確指定官方 Agent 倉庫且另設不同統一倉庫時的 tag 前綴；將既有選單、設定精靈與原生 Panel 下載守衛接入 GitHub CI。
- 同步三份 VERSION、四份 package.json、RFW 三個自家 crate 與 Cargo.lock、Go Agent 預設版本、Compose 標籤及現行文件；保留歷史紀錄、第三方依賴與既有資產釘選。
- 2026-11-09 查核 GitHub 最新正式 Release 為 v1.0.8（2026-11-09T04:04:07Z）；v1.0.9 尚未發布。本次僅靜態核對，未執行本機測試、型別檢查或建置，未提交、推送、發布或部署；執行驗證待後續 CI 與隔離環境驗收。

## v1.0.8 歷史版本準備紀錄

- 宿主安裝器改用 `incus query /1.0/profiles/default`，避開 `profile show` 不支援的 `--format` 參數。
- 嚴格驗證 profile JSON 與唯一 root disk，遇到 API 失敗、無效資料或既有 root 缺少可用 pool 時拒絕修改；沿用既有 root，不接受額外儲存選擇覆寫。
- 守衛使用真實 Python JSON 解析與模擬 Incus，覆蓋錯誤資料、非根同名裝置及失敗不變更情境。
- 同步現行產品版本、Compose 標籤及文件，保留第三方依賴、歷史紀錄與資產釘選。測試與構建僅在 GitHub 執行；結果以對應 commit 的 Actions 為準，不代表正式環境驗收或部署。

## v1.0.7 歷史版本準備紀錄

- 同步根／Agent／ZFS VERSION、四份 package.json、RFW 三個自家 crate 與 Cargo.lock、Go Agent 預設版本、Compose 映像／建置標籤、現行 fixtures 及文件；保留歷史與既有資產釘選。
- 沒有 release override 的手動部署可直接依既有 Compose image 拉取，不依賴 Python／Buildx 或先納管；保留官方 digest 驗證與拉取成功後才停機的順序，並相容僅有 `compose.yaml` 的舊入口。
- OAuth 管理端顯示後端設定的使用者 origin callback；只有舊後端缺少欄位時使用前端公開設定，明確 null／無效設定不回退到管理端 origin，重新載入時清除舊網址。
- 補齊 callback 設定優先順序、換行相容、手動拉取與舊入口回歸案例，排除測試自身日誌造成的私人檔案比對誤判。
- 本次僅靜態核對，未執行本機測試、型別檢查或構建，未提交、推送、發布或部署；執行結果仍待後續 CI 與隔離環境驗收。

## v1.0.6 歷史版本準備（未發布）

- 同步統一版本欄位、Compose 映像／建置標籤及現行文件；Agent／RFW／ZFS 僅同步產品版本資訊。
- `up` 核對部署釘選版本的 registry index digest 與本機 RepoDigests，差異時強制拉取應用映像；同時預先補齊 DB、init 與所選入口映像，成功後才停止服務。跨版本更新由 `update` 固定 latest 後切換部署檔。
- 補齊舊 bootstrap 缺少 `update.py` 連結的相容處理，更新工具納入 Dashboard 必要封裝清單與 GitHub CI 回歸檢查；維持 28 件產物。
- 本次僅靜態核對，未在本機執行測試或構建，未提交、推送、發布或部署。未提交內容無法由遠端 CI checkout，GitHub 測試與構建結果仍待整合後確認。

## v1.0.5 歷史版本準備

- 同步根／Agent／ZFS VERSION、四份 package.json、RFW 三個自家 crate 與 Cargo.lock、Go Agent 預設版本、Compose 映像／建置標籤及現行發行 fixtures 與文件。
- 修正 Agent 遠端 manifest／gzip 持久快取說明，保留歷史版本紀錄、既有資產釘選與 `minimumUpdaterVersion`。
- 本次僅修改來源並靜態核對，未執行本機測試、建置、提交、發布或部署。

## v1.0.4 版本準備

- 同步根／Agent／ZFS VERSION、四份 package.json、RFW 自家 crate 與 Cargo.lock、Agent 預設版本及 Compose 映像／建置標籤。
- 修正備份降權讀取、tar 路徑轉換、PostgreSQL 16 client 與私有 Agent manifest token，補入封存內容及重新導向認證回歸測試。
- 本機關聯守衛、前後端型別檢查與版本契約通過；Docker daemon 未啟動，尚未驗證容器權限與 PostgreSQL 16 實際備份，也未發布或部署。

## v1.0.3 版本準備

- v1.0.2 已遠端發布，現行產品來源版本升為 v1.0.3，保留歷史發行紀錄與既有資產釘選。
- 同步根／Agent／ZFS VERSION、四份 package.json、RFW 三個自家 crate 與 Cargo.lock、Go Agent 預設版本、Compose 映像／建置標籤及 workflow 使用的 fixture。
- 更新現行文件與版本範例，修正統一 Release 產物總數為 28 件（12 件原始產物、12 份 checksum、三份新增 JSON manifest 與 SHA256SUMS）。

本次僅修改來源並靜態核對，未執行測試、建置、提交或發布 v1.0.3。

## v1.0.2 變更

- 同步根／Agent／ZFS VERSION、四份面板 package.json、RFW 三個自家 crate 與 Cargo.lock，以及 Go Agent 預設版本；第三方依賴及實際 ZFS 模組版本不變。
- RFW／ZFS 來源統一位於 `XPayincus-Agent/components/`，同步根／面板規範與中英文架構文件。
- Compose 新增 `docker-compose.yml` 入口、安裝模式、Nginx／Cloudflare Tunnel／外部代理選項；雙前端預設 loopback 3000／3001，保持單一 API。
- 新增舊無 Docker 宿主匯出工具與 [首次匯入指南](XPayincus/server/scripts/LEGACY_HOST_EXPORT.md)，納入原生 Panel 及 Dashboard Compose 來源包；匯出不自動停機、切換或保證 schema 相容。
- Dashboard 封裝與 prepare 階段核對新 Compose 入口、完整建置必要檔案、Nginx 模板及 legacy export 工具／指南，保留原資產命名與 OTA 邊界；現行產物集合為 28 件。

以上為來源變更紀錄，不代表已測試、建置、發布或部署。

## 流程

- `.github/workflows/ci.yml` 在 GitHub 執行，先核對全倉產品版本及 Agent 元件實體目錄、測試 Docker 發布守衛，再進行面板型別檢查、既有守衛、安裝守衛、雙端前端與後端建置、Agent 測試與跨架構建置、宿主元件 shell 語法檢查與 ZFS source 封裝，以及 Compose 的 API／雙前端映像建置。CI 明確疊加 `compose.build.yaml`，確保預設部署改成拉取映像後仍實際建置。
- `.github/workflows/release.yml` 於手動觸發或 `v*` tag 推送時，先執行統一 CI，再檢查根版本，呼叫可重用 Docker workflow 發布映像，並建置 Server/Agent/RFW 的 Linux amd64、arm64 產物，彙整 Dashboard Compose 原始碼包、最小 Compose bundle、ZFS builder 原始碼與 manifests，最後上傳 Actions artifacts。tag 必須與根 `VERSION` 一致；tag 流程成功後自動發布對應 GitHub Release，逐一附加完整 32 件資產。手動觸發須選 `main`，會發布映像及 Actions artifacts，不建立 GitHub Release。兩種流程均不部署或啟動正式 OTA。
- Server 與 RFW 使用各架構原生 runner。RFW 使用 musl、stable Rust、nightly rust-src 與 bpf-linker；Aya 相依使用既有 Cargo.lock，不修改 Cargo 版本。
- `assemble` 依賴所有二進位建置及 Docker 映像發布成功，`publish` 也明確依賴 Docker workflow。產物下載至 `dist/incoming` 各自目錄，不直接合併覆寫。`collect-release-artifacts.mjs` 拒絕重複、異名、非一般檔案與缺件，只複製至空的 `dist/unified`；manifest 再核對完整產物集合。

## GHCR 映像發布

`.github/workflows/docker.yml` 同時提供 `workflow_call` 與 `workflow_dispatch`。tag release 由 `release.yml` 在 CI／version 成功後呼叫；直接手動執行 **Publish Docker Images** 時必須選 `main`，立即按該次選定 commit 的根 `VERSION` 發布，不等待完整 CI／Release 產物，不建立 Git tag 或 GitHub Release。只允許 `xiaolong-taiwan/longshang-xpayincus` 發布到固定 GHCR namespace。

API 與 web 各自在 `ubuntu-24.04`／`ubuntu-24.04-arm` 原生 runner 建置 `linux/amd64`／`linux/arm64`，不使用 QEMU。Buildx 先推送各架構 digest，再合併兩架構 OCI index 至 `ghcr.io/xiaolong-taiwan/longshang-xpayincus-{api,panel-web}:sha-<完整 commit SHA>` 及版本標籤。Web 的 Docker target 與 digest artifact 名稱為 `web`。首次推送各架構 digest 會建立新的 GHCR 套件，工作流程在合併 OCI index 前檢查既有標籤。GHCR 新套件預設為私有，提供公開拉取時須在套件設定調整可見性。已發布的 v1.0.41 及更早部署包使用各自釘選的舊映像。映像發行標籤由根 `VERSION` 推導，發布狀態以 registry 與 Actions 為準。映像設定 OCI title、source、revision、version 等 labels，index 另設定 source／revision／version annotations，發布後檢查架構及來源。GHA cache 按 target／arch 分開；workflow 與 reusable caller 均授予 `packages: write`，使用內建 `GITHUB_TOKEN` 登入。

發布前同時核對 API／web：既有版本 index 的 revision、version、source 與兩種架構必須符合，且內容必須與該 commit 的 SHA index 完全一致，缺少 SHA 證據或不同 commit 一律失敗。所有 Docker workflow 共用 concurrency group 且不取消執行中的發布；重跑保留既有 SHA index，不以新建置覆寫它，再補上尚未發布的版本標籤。手動發布後，之後同版本 Git tag 必須指向相同 commit；若 main 已新增 commit，須升版，不能重新指定舊版映像。兩個 GHCR package 的標籤更新不是跨 package 原子交易，失敗可能留下部分完成標籤，可在同 commit 重跑補齊。

這是 workflow 層的防覆寫規則；具有 package 寫入權的外部工具仍能繞過。應限制其他發布來源與 token 權限。GHCR 首次發布的 package 可見性及 Actions 存取權需由倉庫管理者核對；公開部署需公開 package 或配置拉取認證。來源變更與本機測試不代表已發布映像，實際成功以 Actions 及 registry 為準。

## 本機建置

本機建置需要 Bash、Node 22、pnpm 9.14.2、Go，以及相應 Rust/eBPF 工具鏈。Server/RFW 必須在對應架構的 Linux 原生環境執行，勿將 amd64 Prisma 依賴重新命名為 arm64 產物。

```bash
bash scripts/build-server-release.sh
bash scripts/build-agent-release.sh
bash scripts/build-rfw-release.sh
bash scripts/package-zfs-source.sh
```

每輪發行使用新的 `DIST_DIR`，不同元件可依序共用該目錄。腳本先核對目的地，再於同一檔案系統的暫存區完成產物，以 hard link 原子建立正式檔案；目的檔或符號連結均不能被覆寫，競爭建立同名檔案也會失敗。檔案系統須支援 hard link；失敗可能留下部分完成產物，重試請另用空目錄。JSON／雜湊採 exclusive create，重跑不覆寫。amd64 與 arm64 的 Server/RFW 輸出須收集到同一目錄，再併入 CI 產出的 Dashboard 包，才能執行 `RELEASE_REPOSITORY=owner/repository node scripts/generate-release-manifests.mjs dist/unified`。非 Git 的 Server 來源須設定 `SOURCE_COMMIT` 為實際來源 commit；工作流程使用根倉 commit。

`scripts/release-contract.mjs` 是版本與產物命名的共用入口。所有根層 build／package 腳本、收集器及 manifest 產生器均核對面板根、client、server、docs-site 的 package.json（不含 `v`）、Agent／ZFS VERSION（含 `v`），以及 RFW 的 `rfw`、`rfw-common`、`rfw-ebpf` 三個自家 crate `[package].version`（不含 `v`），要求與根版本逐字一致，包含預發行與 build metadata。Cargo 目前只接受各 crate 明寫的單一雙引號版本，不推測繼承版本；外部依賴版本及真實 ZFS 模組版本不屬於產品版本。全部入口需要 Node 22，不自動改寫版本，也不接受環境變數覆蓋根版本。

Agent 宿主元件以 [bundle／管理文件](XPayincus-Agent/components/README.md) 整合，不新增宿主 bundle 資產，也不改 Agent manifest 或面板 OTA manifest。ZFS source 包保留原根檔案，新增 Debian CI builder／verifier、ZFS status，以及 `host-tools/` 中的 RFW 管理程式、ZFS 收集器、原子 JSON publisher 與 systemd timer 安裝器；完整資產集合維持 32 件。共用契約先要求 `XPayincus-Agent/components/rfw` 與 `XPayincus-Agent/components/zfs` 是實體目錄，拒絕舊頂層元件目錄殘留，再從新路徑核對 RFW crate 與 ZFS 產品版本。Go Agent 不載入 eBPF／ZFS 核心功能，不隨自身升級啟停或替換宿主元件。

## Dashboard Compose 原始碼包

`scripts/package-dashboard-release.sh` 僅供 GitHub Actions 使用，封裝根倉庫 tracked `HEAD`，不讀取未提交的工作目錄修改。CI 必須 checkout 已包含必要檔案的 commit；未提交的工作目錄內容不會進入封裝，不能用編輯完成宣稱已產出完整發行包。

產物固定為 `xpayincus-dashboard-${VERSION}-compose.tar.gz`，與 OTA 的 `xpayincus-panel-*` 分開。保留根 `VERSION`、`XPayincus/package.json`、pnpm lock/workspace、完整 client/server 原始碼與 `XPayincus/deploy/compose`。封裝時另產生 `XPayincus/deploy/compose/compose.release.yaml`，並核對封裝來源的根／panel／client／server 版本。原有 `../..` build context、`incudal-panel` 專案名稱與單一 API 限制不變。

同一次打包另從 committed `download.sh` 輸出可下載的 `xpayincus-compose-${VERSION}.sh`，納入統一索引、個別 `.sha256` 與 `SHA256SUMS`。使用者先驗證入口，再以 `install DIRECTORY VERSION SHA256` 或 `update DIRECTORY VERSION SHA256` 下載該版本 Dashboard 包；部署檔案更新保留私人資料，另執行 `panel.sh up` 才 pull／重建。入口目前僅接受正式 `vX.Y.Z`；完整命令與部署限制見 [Compose 文件](XPayincus/deploy/compose/README.md#安全下載入口建議-pull-部署)。

同一份 committed staging 另由 `scripts/package-compose-bundle.mjs` 產生 `xpayincus-compose-${VERSION}.tar.gz`。只封裝根 `VERSION` 及 `XPayincus/deploy/compose/` 的固定 18 個部署檔：`docker-compose.yml`、`compose.yaml`、`compose.build.yaml`、`panel.sh`、`download.sh`、`README.md`、`https-proxy.conf.example`、`origin-entrypoint.sh`、`edge-nginx.conf.template`、`tunnel-nginx.conf.template`、`Dockerfile`、`Dockerfile.dockerignore`、`api-entrypoint.sh`、`nginx.conf.template`、`web-entrypoint.sh`、產生的 `compose.release.yaml`、`update.py` 與 `operations.py`，共 19 個一般檔案，保留完整相對路徑。逐檔要求可讀、非空、不超過 2 MiB，拒絕符號連結，核對根版本與釘選映像 override；不含 client/server 原始碼、鎖檔、私人設定或額外部署檔。最小 bundle 用於 pull 部署；來源建置仍使用完整 Dashboard 包。

`download.sh install DIRECTORY [latest]` 固定官方最新正式 Release，驗證唯一的最小 bundle 與同 tag `SHA256SUMS`，缺件時拒絕退回完整來源包。顯式 `install-bundle DIRECTORY VERSION SHA256` 使用最小包；既有顯式 `install`／`update` 的完整 Dashboard 包介面與 `.sh` Release 資產保持相容。`scripts/manage.sh` 與 `scripts/agent-menu.sh` 可作 raw 入口，不列入 Release 資產契約。

Dashboard 包、最小 bundle 及來源 install 同時交付 `deploy/compose/update.py`，prepare／package 必要清單檢查缺件。宿主 `panel.sh update` 無參數時固定官方最新正式 Release，從同 tag 的 `SHA256SUMS` 取得最小 bundle checksum，驗證目標及目前官方部署檔，核對 project／路徑／bind mounts 後備份並 up；標準手動部署可納管，自訂衝突拒絕，不改私人資料與 project 識別。顯式參數介面維持僅準備；離線復原工具獨立交付，保留舊版更新器的最小包驗證規則。

發行 override 僅釘選 `ghcr.io/xiaolong-taiwan/longshang-xpayincus-api:${IMAGE_TAG}` 與雙前端共用的 `ghcr.io/xiaolong-taiwan/longshang-xpayincus-panel-web:${IMAGE_TAG}`，不加入 build。`IMAGE_TAG` 為根版本，僅將 Docker tag 不接受的 `+` 轉成 `_`；例如 `v1.0.3+build.1` 對應 `v1.0.3_build.1`。不截斷、不使用 `latest`，超過 128 字元即拒絕；原始版本與包名維持完整 SemVer。有官方 release override 時，`panel.sh up` 核對釘選正式版本的 registry digest 與本機 RepoDigests，差異時強制拉取應用映像，並補齊其餘所需映像；沒有 override 的手動部署直接依既有 Compose image 執行 `pull --policy always`，不要求 Python／Buildx 或先納管。兩者成功才停舊服務，不查詢 GitHub latest，官方部署檔換版使用 `update`。`up build` 疊加 `compose.build.yaml`、加入版本建置標籤並從完整來源建置，另先下載其餘映像。所有模式啟動時均禁止臨時 build／pull。前端以啟動時產生的公開 runtime-config.js 設定網址。根 Docker workflow 負責發布兩種架構映像，Release 彙整前必須成功；來源包或 manifest 本身不代表 registry 已有映像。

`panel.sh` 預設使用 `docker-compose.yml` 引用 `compose.yaml`；若有 `compose.release.yaml`，則改載入 `compose.yaml` 再疊加 override，避免 include 與 override 同名服務衝突。安裝模式透過 `BUILD_CONTEXT=./source` 定位來源，不產生 `.state/build-context.yaml`。發行 override 必須可讀且非空；`up`、`down`、`status`、`logs`、`export`、`import` 共用相同設定，不需手動補上 `--file`。在解壓後的來源包可直接執行（預設 Nginx，啟動前須準備兩站 TLS 憑證；其他模式見 Compose 文件）：

```bash
cd XPayincus/deploy/compose
bash panel.sh init https://pay.example.com https://admin.example.com admin@example.com
bash panel.sh up
bash panel.sh status
```

以 `git archive HEAD` 的明確路徑清單封裝，不收錄 Agent/RFW/ZFS 工作目錄。另排除任意層級的 `secrets`、`.env`、`.env.*`（含範例）、`.git`、`.gitmodules`、`node_modules`、dist、certs、常見私鑰/憑證容器、dump 與 log；拒絕符號連結。保留 Prisma migration SQL。這是路徑過濾，不是任意原始碼內容的密鑰掃描，根倉庫仍不得追蹤硬編碼憑證。`panel.sh init` 於部署時生成本機設定與 secrets，不隨包交付。

`package-dashboard-release.sh` 與 `prepare-compose-release.mjs` 均確認必要來源為可讀、非空的一般檔案，涵蓋 workspace／鎖檔、前後端建置入口及設定、Prisma schema／migration lock、宿主模板、legacy export 工具／指南，以及 `docker-compose.yml`、`compose.yaml`、Dockerfile／ignore、panel／API／origin entrypoint、三份 Nginx 模板、README 與外部 HTTPS 代理範例。缺件會在產生發行 override 或封裝前失敗。Dashboard 包會納入 `release-manifest.json`、個別 `.sha256` 與 `SHA256SUMS`，不放入面板 OTA manifest。

## 產物與 OTA 相容性

| 內容 | 檔名／格式 |
| --- | --- |
| Dashboard Compose 原始碼 | `xpayincus-dashboard-${VERSION}-compose.tar.gz` |
| 最小 Compose 部署 bundle | `xpayincus-compose-${VERSION}.tar.gz`，根 VERSION 與固定部署檔 |
| XPB 離線備份復原工具 | `xpb.py` 及 `xpb.py.sha256`，另隨 Dashboard 來源包附上操作手冊 |
| Compose bootstrap 入口 | `xpayincus-compose-${VERSION}.sh` |
| Server（含雙端面板與原生正式依賴） | `xpayincus-panel-${VERSION}-linux-{amd64,arm64}.tar.gz` |
| Agent | `xpayincus-agent-${VERSION}-linux-{amd64,arm64}` 與單檔 `.gz` |
| Agent 舊格式 manifest | `manifest.json`，保留 `files.linux-amd64/linux-arm64`、`name/sha256/size/gzip` |
| 面板 OTA manifest | `ota-manifest.json` 與 `xpayincus-panel-${VERSION}-ota-manifest.json`，schemaVersion 1 |
| RFW | `xpayincus-rfw-${VERSION}-linux-{amd64,arm64}` |
| ZFS builder 原始碼 | `xpayincus-zfs-builder-${VERSION}-source.tar.gz`，不是核心模組 |
| 統一索引 | `release-manifest.json`，包含 ZFS source-only 狀態與執行需求 |
| 雜湊 | 個別產物 `.sha256` 與 `SHA256SUMS`，後者涵蓋產物及三份新增 JSON manifest，不自我雜湊 |

表中的 `${VERSION}` 取自根 `VERSION`；下載前須確認對應的正式 Release 已存在。

manifest 產生前目錄必須恰有 14 個一般檔案：Dashboard 包、最小 Compose bundle、Compose bootstrap 腳本、`xpb.py`、ZFS source 包、兩個 panel tarball、兩個 Agent 二進位與兩個 `.gz`、兩個 RFW 二進位、Agent `manifest.json`。多餘檔案（含舊版、異名、既有 checksum／輸出 manifest）、缺件、目錄及符號連結均拒絕。收集器只接收 9 件建置產物，其餘五件由 assemble 封裝產生，不要求 incoming 預先提供最小 bundle。Agent manifest 的 `files` 必須恰為 `linux-amd64` 與 `linux-arm64`，每項名稱、壓縮檔 SHA256、大小與 `gzip: true` 均核對。完成後再次核對原始 14 件、14 份個別 checksum、三份新增 JSON 與 `SHA256SUMS`，共 32 件；`SHA256SUMS` 共 17 筆。統一索引保留 `compose.artifact` 指向完整 Dashboard 包，新增 `compose.bundle` 指向最小包，兩者皆列入 artifacts 的 URL／大小／SHA256；不將 Compose 包或 bootstrap 混入 OTA。

面板 OTA manifest 的 artifacts 僅列出兩個面板 tarball。舊 updater 只按 platform/arch 選取第一個相符產物，混入 Agent/RFW 會選錯，故統一索引與 OTA 索引分開。封裝保留 `client/dist/user`、`client/dist/admin`、`server/dist`、Prisma schema/migrations/config、templates、deploy、鎖檔、正式依賴、OTA/驗收腳本與 `version.json`。現行最低 updater 版本為 `v1.0.3`。

原生 Panel 的 `build-server-release.sh` 另明確複製 `server/scripts/export-legacy-host.mjs` 與 `server/scripts/LEGACY_HOST_EXPORT.md`，不將整個 server 測試／開發腳本目錄納入。解壓後可直接以 Node 執行工具，仍需 Linux、相容的 PostgreSQL CLI；指南的 Compose 相對連結在原生包內也保留有效。這是交付工具，不會在建置、OTA 或服務啟動時自動執行匯出。

根層 OTA manifest 與統一索引使用 `product: xpayincus`、`releaseChannel: unified-v1` 識別統一發行。新版面板 updater 要求 OTA schemaVersion 為數字 1、product/channel 相符，且 version/gitTag 與目標 Release tag 完全一致；缺少 channel 的歷史 `v1.5.9` 不會被當作統一通道更新。只有目標版本、平台、架構相符且唯一的 panel `.tar.gz` 可以使用，名稱與 URL 也必須對應該 Release 的唯一下載資產。

更新發現依語意版本降序排列，僅將嚴格高於目前版本的項目列為可更新；目前 tag 不在清單、重新發布舊 tag 或 build metadata 差異都不能觸發降版。預設／`auto`／`artifact` 模式透過 Releases API 與有效 OTA manifest 判斷，不因統一倉庫存在 `.git` 就自動允許 Git fallback。只有管理者明確設定 `SYSTEM_UPDATE_APPLY_MODE=git` 才允許來源建置入口；worker 仍保留既有 fallback 實作，這項入口守衛不代表 worker 已移除 fallback。

歷史面板 **v1.5.9 → 統一版 v1.0.x（含 v1.0.0、v1.0.1、v1.0.2、v1.0.3）必須受控遷移，不自動降版**。release channel 只區分發行身分，不改寫版本大小或宣稱資料庫相容。遷移前須另行授權、備份資料庫與設定、核對 schema／部署方式及回復方案，並於隔離環境驗證；不可改寫目前版本或利用 Git fallback 繞過降版守衛。既有舊 updater 不會因遠端 manifest 新增 channel 就自動取得這些保護，必須在受控遷移時確認 updater 版本。

Agent 根層腳本維持原有 Go 建置旗標、未壓縮／gzip 包名與 manifest 欄位，改在暫存區完成後以不覆寫方式交付。雜湊對應壓縮檔位元組，自升級先校驗再解壓，並維持由面板同源提供下載。離線使用時將 `manifest.json` 與兩架構 `.gz` 一起放入既有 Agent release 目錄；不以統一 manifest 取代它。面板 OTA 會保留既有 `agent-release`，本流程不強制覆寫已部署的 Agent。新版面板預設使用統一遠端倉庫；既有明確設定仍優先，需核對後端來源設定並重啟後端才能套用來源程式變更。

SHA256 由 workflow 對實際建置檔案計算。tag 流程將彙整後的 32 件檔案逐一上傳至目前 repository、根 VERSION 對應的 GitHub Release，發布前檢查檔案數、最小 bundle 與其 checksum 存在，並執行 `sha256sum --check SHA256SUMS`，供 manifest 內的下載 URL 使用；手動觸發只保留 Actions artifacts，不提供對應的 Release 下載資產。直接把整個 Actions artifact zip 當成單一 Release 資產不符合既有 OTA。

## Agent 統一 Release 來源

面板預設來源為 `XiaoLong-Taiwan/longshang-xpayincus`。設定 `INCUDAL_RELEASE_REPOSITORY=owner/unified-repository` 並清空舊 `INCUDAL_AGENT_RELEASE_REPOSITORY` 可改用其他統一倉庫。Agent 專用倉庫設定非空時優先；選中官方統一倉庫或與統一設定相同的倉庫時使用 `v*`，其他明確指定的 Agent 倉庫預設為 `agent-v*`。`INCUDAL_AGENT_RELEASE_TAG_PREFIX` 未設定時自動依來源選擇，明確設空值代表使用 `v*`，設為 `agent-` 代表 `agent-v*`。這個前綴同時套用清單篩選及指定版本下載，不會在回退下載時固定改回舊 tag。

Agent 安裝模板沒有固定 GitHub 倉庫，維持 `/api/agent/manifest.json` 與 `/api/agent/binary` 同源代理；宿主安裝模板也使用這條路徑。無需將 release token 注入宿主機。靜態 production readiness 現在也接受統一來源。`INCUDAL_AGENT_RELEASE_DIR`、自訂 binary URL + SHA256 及舊配置均保留。修改來源後需重啟後端；面板 OTA 倉庫另以 `SYSTEM_UPDATE_RELEASE_REPOSITORY` 設定，不會隱式變更。Compose 的 `.env` 支援 `INCUDAL_RELEASE_REPOSITORY` 與 `INCUDAL_AGENT_RELEASE_REPOSITORY`，並明確傳入 API；其他額外 API 設定仍須透過部署設定明確注入。

遠端代理優先讀取 Release 的 Agent `manifest.json`，核對版本、schema、`minimumUpdaterVersion` 格式、雙架構檔名及資產大小，按 manifest 下載兩架構資產，支援 `xpayincus-agent-${VERSION}-linux-{amd64,arm64}.gz`；SHA256 對應壓縮檔位元組，保留 manifest 的 `gzip` 語意，由安裝器／Agent 校驗後解壓。只有缺少 Agent manifest 時，才回退到兩架構未壓縮二進位並自行計算 SHA256；無效 manifest 或資產驗證失敗會直接拒絕。統一 manifest 與 Actions artifacts 不取代 Agent manifest；統一 Release 仍須提供完整 32 件資產。私有倉庫沿用 `INCUDAL_AGENT_RELEASE_TOKEN`。

首次 manifest／安裝或更新下載請求會按需取得資產，兩架構全部通過版本、大小與 SHA256 驗證後才原子發布持久快取；後續 binary 由本地提供，重啟後仍可使用。快取以 repository、tag prefix 與版本隔離，保留舊版本供已發出的更新 URL 使用，目前不自動清除。`INCUDAL_AGENT_CACHE_DIR` 可指定服務帳號可寫的絕對目錄；預設為 `$XDG_CACHE_HOME/xpayincus-agent`，未設定 XDG 時為 `~/.cache/xpayincus-agent`。Compose 使用 `/opt/incudal/config/agent-cache`，沿用 `./config` 持久掛載及 UID 1000 權限。最新 Release 每五分鐘按請求重新探索；探索網路失敗時可沿用已驗證快取，無效 manifest／資產不會被舊快取繞過。`INCUDAL_AGENT_RELEASE_DIR` 仍優先讀取手動準備的完整本地資產，設定後不自動覆寫；無效本地 manifest 直接拒絕。

宿主安裝模板的 RFW 與 ZFS 舊獨立倉庫引用仍是已核驗舊版資產來源：RFW 需相符的版本及預先核驗 SHA256，ZFS 需匹配核心的實際模組。統一 Release 發布不會自動切換這些釘選來源，也不會以 ZFS builder 原始碼取代核心模組。

## ZFS 與 RFW 限制

ZFS 核心模組依賴 Debian 版本、CPU 架構、目標 kernel ABI、完整 matching headers、DKMS 與實際 ZFS 版本，不能由通用 Ubuntu runner 宣稱建置成功。統一發行封裝產品 VERSION、builder、管理工具與文件的來源，manifest 明示 `kernelModulesBuilt: false`。需在專用 Debian 編譯主機另行執行既有 `zfs-builder.sh --kernel <kernel>`，該腳本仍會詢問確認，並安裝套件及 DKMS 模組，不適合直接嵌入無人值守 CI。

待取得實際模組後，另記錄 ZFS 真實版本、kernel、architecture、vermagic 與 SHA256；不能把 ZFS 模組版本硬改為產品 v1.0.7，也不能跨 kernel 使用。Secure Boot 環境可能需要模組簽章。載入與實機驗證應在專用主機進行，不在面板 Compose 內執行。

RFW 產物名稱以根 VERSION 表示統一發行版本，Rust 三個自家 crate 版本由各自 Cargo.toml 維護，共用入口要求與根版本一致，建置腳本不會自動改寫；執行仍需 Linux 5.15+、XDP 支援及足夠權限。既有宿主安裝腳本仍釘選既有 RFW 版本與 SHA256，不會自動切換為統一 Release 產物。

## 驗證與部署邊界

本機可執行 `node scripts/test-compose-release.mjs` 與 `python3 scripts/test-compose-bundle.py`：前者實際封裝暫存 bundle，測試 collect、14／32 件集合、manifest URL／大小／SHA256、17 筆 SHA256SUMS 及 OTA 邊界；後者建立真實 tar.gz，逐檔比對下載端清單與內容，執行 `download.sh` 內嵌 archive 驗證器，測試缺件、空檔、過大檔案、錯版、錯誤 override 與符號連結拒絕。Windows fixture 模擬部署符號連結與 shell 語法呼叫，符號連結拒絕案例留由 Linux CI 執行。

完整測試與建置由 GitHub CI 執行，是否通過須查閱對應 commit 的 Actions 紀錄。Release 流程另負責雙架構產物、完整集合與 SHA256 檢查；是否已發布及資產是否齊全，須核對對應 tag 的 Release 與 32 件資產。CI 成功、Release 發布與目標主機驗收是不同證據。

部署前仍須在隔離環境驗證資料庫還原、歷史版本受控遷移、OTA 與 Agent 升級，並核對兩架構 tarball 內容及原生 Prisma 相依。Compose 建置不代表已完成容器啟動、TLS、登入或付款流程驗收；ZFS 模組須另行建置並在目標核心實機載入驗證。推送相符 tag 會自動發布 Release，正式部署與 OTA 仍需另行授權。
