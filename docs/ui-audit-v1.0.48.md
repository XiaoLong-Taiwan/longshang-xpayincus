# XPayincus v1.0.48 介面驗收對照

**本文件依倉庫程式碼整理，不代表線上實測、正式發行或驗收通過。** 表中列出 v1.0.47 介面稽核的 104 項需求、目前程式行為與可重複執行的檢查。檔案連結相對於本文件，版本狀態請另核對 [VERSION](../VERSION) 及正式發行紀錄。

## 如何使用

- 依原稽核編號搜尋。A 到 D 涵蓋資料、導覽、可及性及選購，E 到 H 涵蓋實例、帳務、維運及支援。
- 使用隔離環境、合成資料及不同權限的測試帳號。付款、提款、轉移、刪除、復原及更新以測試通道或模擬回應驗證，避免操作正式資料。
- 每次記錄版本、角色、語系、主題、瀏覽器、視窗尺寸、前置資料、實際步驟、預期與實際結果。發現差異時附上編號及已去識別的證據。
- 表中尺寸以 CSS 像素為準，命令列視窗另以字元計。畫面尺寸模擬無法涵蓋實體鍵盤、瀏海、讀屏及行動瀏覽器縮放行為，相關項目須另做裝置驗證。

## A　資料正確性與入口（14 項）

| 編號 | 需求 | 程式行為 | 主要檔案 | 驗收做法與範圍 |
| --- | --- | --- | --- | --- |
| A01 | 概覽單次刷新 | 掛載與啟用共用啟停函式，隱藏分頁時暫停，回應按請求序號套用。 | [Dashboard](../XPayincus/client/src/views/DashboardView.vue) | 反覆進出三次。前景至多一個 15 秒計時器，離頁為零。延遲舊請求並確認新值不回退。 |
| A02 | 餘額未知與零元 | 分別載入各資料來源。餘額未取得時顯示破折號，更新失敗留舊值、時間與重試。 | [Dashboard](../XPayincus/client/src/views/DashboardView.vue) | 依序模擬首次失敗、零元、成功後斷線，核對其他卡片仍可操作。 |
| A03 | 收合導覽保留權限 | 先依帳號及設定篩選。圖示模式直接列出獲授權項目，展開後恢復分組偏好。 | [SideNav](../XPayincus/client/src/components/layout/SideNav.vue) | 以一般帳號和管理員各比對收合前後連結集合。管理員可到備份與訂單。 |
| A04 | 首頁目錄四種狀態 | 分開載入、失敗、空目錄與有貨狀態，重試只重抓目錄資料。 | [Portal](../XPayincus/client/src/views/PortalView.vue) | 以慢回應、伺服器錯誤、零筆和有貨回應切換，確認品牌與支援入口仍可用。 |
| A05 | 公開地區計數 | 依公開地區與有貨套餐的關聯，按地區代碼去重。 | [Portal](../XPayincus/client/src/views/PortalView.vue) · [publicCatalog](../XPayincus/client/src/utils/publicCatalog.ts) | 準備重複地區、空清單與全售罄。此數字代表目錄涵蓋範圍，無法證明每個節點都有庫存。 |
| A06 | 免費站價格語意 | 首頁和市場共用金額格式與站點模式。設定未載入顯示價格未定，免費站有價格的方案標示站內餘額。 | [useCatalogDisplay](../XPayincus/client/src/composables/useCatalogDisplay.ts) · [Market](../XPayincus/client/src/views/MarketView.vue) | 以同一方案切換兩種站點模式，對照建立頁，分別核對零元、非零與尚無資料。 |
| A07 | 首頁只推薦現貨 | 先找有貨方案，最多列四張推薦。售罄時由市場提供通知入口。 | [Portal](../XPayincus/client/src/views/PortalView.vue) · [Market](../XPayincus/client/src/views/MarketView.vue) | 設定零、一、四件現貨，核對卡數與按鈕去向，不以售罄方案補滿。 |
| A08 | 提款審核分頁 | 提款佇列依狀態取分頁及總數，另查待處理數，尾頁失效時回到有效頁。 | [HostingWithdrawals](../XPayincus/client/src/views/admin/HostingWithdrawalsView.vue) · [ListPagination](../XPayincus/client/src/components/ListPagination.vue) | 準備 101 筆同狀態申請，找到第 101 筆並移出此狀態，檢查末頁與總數。 |
| A09 | 逐筆鎖定審核 | 處理中集合與付款證明、原因草稿均以申請 ID 區分，送出後重新查詢。 | [HostingWithdrawals](../XPayincus/client/src/views/admin/HostingWithdrawalsView.vue) | 延遲甲列、快速完成乙列並連點兩列。各列只送一次，失敗的草稿可核對。 |
| A10 | 提款載入失敗 | 清單保留錯誤提示、上次查詢與重試。資料未刷新時阻擋再次變更。 | [HostingWithdrawals](../XPayincus/client/src/views/admin/HostingWithdrawalsView.vue) | 測首次失敗及有舊資料時斷線，確認不顯示空佇列，恢復後再審核。 |
| A11 | 管理使用者表 | 依內容容器決定顯示方式。寬度達 75rem 才用固定欄表格，較窄時改用卡片。 | [Users](../XPayincus/client/src/views/admin/UsersView.vue) | 在 1024、1280、1366px 各展開及收合側欄，檢查長帳號、餘額與操作能同時辨認。 |
| A12 | 通知失敗可重試 | 最近訊息與未讀操作各有錯誤處理，讀取失敗保留已知清單及查詢時間。 | [NotificationBell](../XPayincus/client/src/components/NotificationBell.vue) | 離線開鈴鐺，再測標記已讀失敗與重試，確認紅點、未讀數和列表一致。 |
| A13 | 工單可選後續實例 | 每頁搜尋十筆，數字另查實例 ID，選取及送單前核對所有權。 | [TicketInstancePicker](../XPayincus/client/src/components/tickets/TicketInstancePicker.vue) · [Tickets](../XPayincus/client/src/views/TicketsView.vue) | 以超過百筆的帳號按名稱及 ID 找第 101 筆，再讓權限失效，確認草稿保留且無法誤送。 |
| A14 | 批次操作範圍 | 宿主摘要讀資源彙總與實例總數。遷移目的地每頁 20 筆。批次設定鎖定預覽時的 ID，限制 1 至 1000 筆。 | [HostInstancesTab](../XPayincus/client/src/components/host/HostInstancesTab.vue) · [BatchConfigModal](../XPayincus/client/src/components/host/BatchConfigModal.vue) · [HostInfoTab](../XPayincus/client/src/components/host/HostInfoTab.vue) · [MigrateHostModal](../XPayincus/client/src/components/host/MigrateHostModal.vue) | 分別選 0、999、1000、1001 筆，核對本頁、符合、已選及跨頁數量。比對預覽與送出 ID，超限應阻擋。 |

## B　導覽、版面與返回（14 項）

| 編號 | 需求 | 程式行為 | 主要檔案 | 驗收做法與範圍 |
| --- | --- | --- | --- | --- |
| B01 | 平板導覽寬度 | 768 至 1199px 預設收合為圖示欄，仍可手動展開。手機使用抽屜。 | [AppLayout](../XPayincus/client/src/components/layout/AppLayout.vue) · [SideNav](../XPayincus/client/src/components/layout/SideNav.vue) | 切換 767、768、820、912px，檢查搜尋、返回與主操作可見性。 |
| B02 | 換尺寸時關閉浮層 | 監聽平板及桌面分界，重設抽屜及頁首選單，另外保留寬螢幕的收合偏好。 | [AppLayout](../XPayincus/client/src/components/layout/AppLayout.vue) | 從手機開抽屜，切至 820、1024、390px，再回桌面。檢查遮罩、捲動與展開狀態。 |
| B03 | 抽屜可用鍵盤開關 | 開啟時隔離背景並限制焦點。關閉鍵、遮罩、Esc 或歷史返回可先收起抽屜。 | [AppLayout](../XPayincus/client/src/components/layout/AppLayout.vue) · [SideNav](../XPayincus/client/src/components/layout/SideNav.vue) · [dialogFocus](../XPayincus/client/src/directives/dialogFocus.ts) | 用 Tab 和 Shift＋Tab 繞行。按 Esc 或瀏覽器返回應留在原頁並回到觸發鍵。 |
| B04 | 群組與圖示名稱 | 可收合群組使用按鈕與 aria-expanded、aria-controls，其他標題用 h2。收合後連結保留名稱及提示。 | [SideNav](../XPayincus/client/src/components/layout/SideNav.vue) | 在瀏覽器的無障礙樹檢查群組、圖示與 aria-controls 對應的連結，連續收合後狀態應正確。 |
| B05 | 頁首選單互斥 | 語言、帳號及鈴鐺共用關閉流程，觸發鍵提供展開狀態，切頁會收起選單。 | [AppLayout](../XPayincus/client/src/components/layout/AppLayout.vue) · [NotificationBell](../XPayincus/client/src/components/NotificationBell.vue) | 快速交替開啟三者，只留最後一個。再以 Enter、Esc、點外部及切頁驗證焦點。 |
| B06 | 短視窗通知面板 | 依動態可視高度與安全區限制面板，訊息列可獨立捲動。 | [NotificationBell](../XPayincus/client/src/components/NotificationBell.vue) | 在 568×320、844×390 及文字放大 200% 時操作關閉、第一筆訊息與查看全部。 |
| B07 | 長名稱與語系切換 | 工作區依寬度縮減頁首文字，公開頁站名截短並在窄屏收起副標。 | [AppLayout](../XPayincus/client/src/components/layout/AppLayout.vue) · [PublicSiteHeader](../XPayincus/client/src/components/public/PublicSiteHeader.vue) | 使用長站名和長帳號切換三語。檢查導覽、登入或帳戶、通知仍可點。 |
| B08 | 返回清單位置 | 依瀏覽歷程記住工作區捲動位置與聚焦連結，等資料展開後嘗試復位，使用者操作會中止復位。 | [useWorkspacePosition](../XPayincus/client/src/composables/useWorkspacePosition.ts) · [AppLayout](../XPayincus/client/src/components/layout/AppLayout.vue) | 從長清單進詳情後返回，測慢載入與主動捲動。紀錄限頁內記憶體 40 筆，復位最多等待五秒。 |
| B09 | 分享篩選與頁碼 | 訂單保留類型、狀態、日期及頁次。任務保留類別、來源、狀態與頁次，市場保留公開規格。 | [useOrderQuery](../XPayincus/client/src/composables/useOrderQuery.ts) · [Tasks](../XPayincus/client/src/views/TasksView.vue) · [Market](../XPayincus/client/src/views/MarketView.vue) | 清除篩選、重整、開新頁及歷史返回。檢查新產生的網址不含帳號或自由搜尋詞。 |
| B10 | 區分首次與背景載入 | 任務、日誌和宿主狀態區別初次讀取及後續更新，保留最近成功資訊並防止過期回應回寫。 | [Tasks](../XPayincus/client/src/views/TasksView.vue) · [Logs](../XPayincus/client/src/views/LogsView.vue) · [HostStatus](../XPayincus/client/src/views/HostStatusView.vue) | 先發慢查詢，再發快速查詢，接著模擬背景失敗。確認列表、焦點與時間仍對應目前條件。 |
| B11 | 跨多頁快速定位 | 共用分頁提供首尾、前後頁及輸入跳頁。每頁筆數由有提供選項的呼叫頁決定。 | [ListPagination](../XPayincus/client/src/components/ListPagination.vue) | 測空清單、單頁、千頁與無效輸入。超出頁數要限縮，刪除尾頁末列另核對呼叫頁重查。 |
| B12 | 依內容限制版心 | 一般工作區上限 1680px，系統設定靠左，寬度上限 76rem、說明 78ch，個人設定另限 67rem。 | [AppLayout](../XPayincus/client/src/components/layout/AppLayout.vue) · [SystemConfig](../XPayincus/client/src/views/admin/SystemConfigView.vue) · [Profile](../XPayincus/client/src/views/ProfileView.vue) | 在 1440、1920、2560px 檢查欄位與儲存按鈕距離。各列表及監控可用寬度另按內容比較。 |
| B13 | 手機安全區 | 入口與工作區、彈窗及短通知配合瀏覽器安全區，橫向缺口與下緣分開留白。 | [index.html](../XPayincus/client/index.html) · [AppLayout](../XPayincus/client/src/components/layout/AppLayout.vue) · [main.css](../XPayincus/client/src/styles/main.css) | 在有瀏海的裝置旋轉、收合網址列、叫出鍵盤，檢查末列操作及重複留白。 |
| B14 | 快速導覽與近期項目 | 按鈕或 Ctrl／Cmd＋K 搜尋已授權項目。近期僅保留五個導覽路徑，換帳號清除。 | [AppLayout](../XPayincus/client/src/components/layout/AppLayout.vue) · [SideNav](../XPayincus/client/src/components/layout/SideNav.vue) | 用觸控和鍵盤搜尋，檢查終端、輸入框與對話框不被攔鍵，搜尋詞不列入近期。 |

## C　可及性與共用控制項（16 項）

| 編號 | 需求 | 程式行為 | 主要檔案 | 驗收做法與範圍 |
| --- | --- | --- | --- | --- |
| C01 | 登入欄位有名稱 | 兩端登入的帳號、密碼、一次性驗證碼及復原碼都有標籤關聯與提示，保留自動填寫屬性。 | [Login](../XPayincus/client/src/views/LoginView.vue) · [AdminLogin](../XPayincus/client/src/views/admin/AdminLoginView.vue) | 點標籤並用讀屏檢查焦點、錯誤和欄位名稱，切換驗證方式後再測一次。 |
| C02 | 圖示按鈕說明動作 | 為關閉、重試等圖示按鈕補可存取名稱，重複列可附目標。 | [BackupManager](../XPayincus/client/src/components/BackupManager.vue) · [SnapshotManager](../XPayincus/client/src/components/SnapshotManager.vue) · [Toast](../XPayincus/client/src/components/Toast.vue) | 在瀏覽器的無障礙樹檢查同頁多個圖示，逐一確認名稱、作用對象及裝飾圖示是否重複朗讀。 |
| C03 | 觸控尺寸及部分選取 | 窄屏或觸控裝置放大常用控制項。實例全選使用原生勾選框並設定部分選取。 | [main.css](../XPayincus/client/src/styles/main.css) · [Instances](../XPayincus/client/src/views/InstancesView.vue) | 由零筆改成部分、整頁再清空。量測相鄰目標與間距，常用按鈕以 44px 為目標，小按鈕另核對。 |
| C04 | 淺深主題對比 | 次要文字及輸入提示使用主題色彩變數，提示文字保留完整不透明度。 | [kawaii-cloud.css](../XPayincus/client/src/styles/kawaii-cloud.css) · [main.css](../XPayincus/client/src/styles/main.css) | 分別取兩種主題的實際前景與背景，含懸停。一般文字以 4.5 比 1 為門檻，另測大字及控制邊界。 |
| C05 | 字級與數字可讀性 | 工作區、公開頁和彈窗把指定的極小字級提升至 0.75rem，金額元件採等寬數字。 | [main.css](../XPayincus/client/src/styles/main.css) · [BillingAmount](../XPayincus/client/src/components/BillingAmount.vue) | 放大文字至 200%，逐項檢查關鍵金額、期限和操作是否完整。局部樣式仍需實際量測。 |
| C06 | 觸控輸入避免自動放大 | 窄屏及粗指標環境將常用輸入、選單及文字區設為至少 16px，排除終端輔助輸入。 | [main.css](../XPayincus/client/src/styles/main.css) · [index.html](../XPayincus/client/index.html) | 在 iOS Safari 切換登入、金額、驗證碼和工單欄位，試開關鍵盤與手動縮放。 |
| C07 | 常用元件圓角 | 共用控制項透過同一個 8px 變數定義圓角，保留狀態點、頭像等獨立造型。 | [main.css](../XPayincus/client/src/styles/main.css) · [tailwind.config.js](../XPayincus/client/tailwind.config.js) | 同頁對照卡片、欄位、選單、彈窗與圓形狀態點，留意局部規則是否覆蓋共用值。 |
| C08 | 共用色彩及控制項 | 主題檔提供表面、文字及狀態色。共用樣式集中控制高度、焦點、提示及圓角，保留舊頁相容規則。 | [kawaii-cloud.css](../XPayincus/client/src/styles/kawaii-cloud.css) · [main.css](../XPayincus/client/src/styles/main.css) | 兩主題抽查登入、概覽、市場、實例、終端、錢包、工單、使用者、更新及娛樂，檢查狀態能靠文字辨認。 |
| C09 | 動作層級 | 共用主、次、文字和危險按鈕。首頁導購及實例刪除分別套用主操作與危險樣式。 | [main.css](../XPayincus/client/src/styles/main.css) · [Portal](../XPayincus/client/src/views/PortalView.vue) · [InstanceDetail](../XPayincus/client/src/views/InstanceDetailView.vue) | 對照選購、付款、退款和刪除。檢查同一任務下一步清楚，送出中按鈕位置與動詞穩定。 |
| C10 | 彈窗焦點與關閉 | 焦點指令管理最上層、隔離背景及關閉後回焦。標示忙碌的彈窗會攔截重複提交和誤關。 | [dialogFocus](../XPayincus/client/src/directives/dialogFocus.ts) · [SensitiveVerificationModal](../XPayincus/client/src/components/SensitiveVerificationModal.vue) · [BackupManager](../XPayincus/client/src/components/BackupManager.vue) | 疊開驗證框，測 Tab、Shift＋Tab 及 Esc 只影響最上層。再測送出中與切頁後的焦點。 |
| C11 | 短視窗表單 | 彈窗依動態高度與安全區限制尺寸，窄屏允許操作換行，短視窗保留標題與操作列。 | [main.css](../XPayincus/client/src/styles/main.css) · [SensitiveVerificationModal](../XPayincus/client/src/components/SensitiveVerificationModal.vue) | 在 320px 寬、390px 高橫屏及鍵盤開啟時，從首欄移至末欄再檢查錯誤和提交鍵。 |
| C12 | 高風險操作確認 | 刪除實例、刪除映像及審核提款共用確認框，取消鍵先取得焦點，換頁或換帳號即取消。 | [ActionConfirmation](../XPayincus/client/src/components/ActionConfirmation.vue) · [InstanceDetail](../XPayincus/client/src/views/InstanceDetailView.vue) · [HostingWithdrawals](../XPayincus/client/src/views/admin/HostingWithdrawalsView.vue) | 在隔離環境檢查取消後零寫入、預設焦點安全、確認中無重送，權限與原有驗證仍生效。 |
| C13 | 通知與持續錯誤 | 成功通知使用狀態朗讀，錯誤使用警示。最多顯示三則，短視窗僅露出最新一則，提款等清單另有頁內重試。 | [Toast](../XPayincus/client/src/components/Toast.vue) · [ToastContainer](../XPayincus/client/src/components/ToastContainer.vue) · [HostingWithdrawals](../XPayincus/client/src/views/admin/HostingWithdrawalsView.vue) | 連發五則長訊息，檢查底部按鈕、鍵盤關閉與讀屏。短通知消失後仍能找到清單錯誤。 |
| C14 | 頁籤鍵盤操作 | 帳務頁籤以選取狀態與受控面板相連，支援鍵盤與捲入可視區。系統設定沿用子路由。 | [BillingTabs](../XPayincus/client/src/components/BillingTabs.vue) · [Wallet](../XPayincus/client/src/views/WalletView.vue) · [Billing](../XPayincus/client/src/views/admin/BillingView.vue) · [SystemConfig](../XPayincus/client/src/views/admin/SystemConfigView.vue) | 按方向鍵、Home、End 切換，核對朗讀與焦點。重整或返回時再檢查各頁支援的狀態。 |
| C15 | 不用滑鼠操作 | 公開站選擇、查看規格及通知項目改用可聚焦的按鈕或連結。 | [Portal](../XPayincus/client/src/views/PortalView.vue) · [Market](../XPayincus/client/src/views/MarketView.vue) · [NotificationBell](../XPayincus/client/src/components/NotificationBell.vue) | 只用 Tab、Enter 和空白鍵走完選購、查看通知及開工單，檢查遮罩和內外層不重複停靠。 |
| C16 | 降低動態效果 | 系統要求降低動態時，縮短動畫與過場、限制重播並取消平滑捲動。 | [main.css](../XPayincus/client/src/styles/main.css) · [useReveal](../XPayincus/client/src/composables/useReveal.ts) · [Portal](../XPayincus/client/src/views/PortalView.vue) | 啟用降低動態並模擬慢載入。檢查首屏文字、訂單和任務狀態無須等待動畫即可讀。 |

## D　公開選購與工作首頁（14 項）

| 編號 | 需求 | 程式行為 | 主要檔案 | 驗收做法與範圍 |
| --- | --- | --- | --- | --- |
| D01 | 到貨通知接續登入 | 登入返回連結保留來源、套餐、方案、地區及通知意圖。返回後重新核對，仍需手動確認。 | [MarketStockAlerts](../XPayincus/client/src/components/public/MarketStockAlerts.vue) · [Market](../XPayincus/client/src/views/MarketView.vue) | 分別模擬仍售罄、已補貨、方案移除與取消。地區依 API 可識別的宿主地點確認，不自動改訂全部。 |
| D02 | 訂閱同步失敗 | 新增成功先保留已確認的訂閱，重新取得清單失敗仍能重試，送出期間阻擋重複點擊。 | [MarketStockAlerts](../XPayincus/client/src/components/public/MarketStockAlerts.vue) | 讓新增成功後的讀取失敗，再重新連線，檢查同一方案與地點只有一筆。 |
| D03 | 符合條件的起價 | 先篩出符合規格的方案，再按庫存及可售月均排序。只有售罄方案符合時保留狀態。 | [publicCatalog](../XPayincus/client/src/utils/publicCatalog.ts) · [Market](../XPayincus/client/src/views/MarketView.vue) | 同套餐設定低價一核、高價四核，篩至少四核後比對起價、選中方案、比較與建立頁。 |
| D04 | 市場條件分享 | 解析與產生網址共用公開規格欄位，無效值提供提示，支援清除條件。 | [publicCatalog](../XPayincus/client/src/utils/publicCatalog.ts) · [Market](../XPayincus/client/src/views/MarketView.vue) | 帶 CPU、記憶體、磁碟、類型和預算重開新頁。測無效數值及清除後的結果與網址。 |
| D05 | 選購後可回原卡 | 選中項目後提供摘要及查看規格，詳情與返回清單都會移動焦點及捲動位置。 | [Market](../XPayincus/client/src/views/MarketView.vue) | 以 20 筆目錄分別選第一、中間、末筆，在手機和平板往返，確認原卡與比較選擇保留。 |
| D06 | 四方案比較 | 可固定基準、只看差異、切換對照及清空。選擇暫存後僅在分頁依帳號記住最多四組識別碼。 | [CatalogComparison](../XPayincus/client/src/components/public/CatalogComparison.vue) · [catalogComparison](../XPayincus/client/src/stores/catalogComparison.ts) | 手機比兩項，寬屏比四項。變更庫存、換帳號及停用儲存後核對選項和提示。 |
| D07 | 當期與月均分列 | 市場列週期總額、月均與現行零設定費。應付額留待建立頁核對，優惠和餘額依最新資料。 | [Market](../XPayincus/client/src/views/MarketView.vue) · [useCatalogDisplay](../XPayincus/client/src/composables/useCatalogDisplay.ts) · [InstanceCreate](../XPayincus/client/src/views/InstanceCreateView.vue) | 比對月繳、年繳、免費和報價失敗。實扣以最終確認為準，非零設定費需另有計價支援。 |
| D08 | 首屏選購導引 | 訪客可直接看有貨方案，亦可先選用途、地區及預算，並保留登入或控制台入口。 | [Portal](../XPayincus/client/src/views/PortalView.vue) | 未登入時略過導引或組合三項條件，核對市場結果。空目錄時仍可取得支援。 |
| D09 | 推薦規格可核對 | 以同一方案產生價格、CPU、記憶體、磁碟與流量，沿用所屬套餐的網路模式。自訂方案另標套餐上限。 | [Portal](../XPayincus/client/src/views/PortalView.vue) · [publicCatalog](../XPayincus/client/src/utils/publicCatalog.ts) | 逐張開啟推薦卡，核對來源、方案 ID 和各規格，缺值時檢查未知提示。 |
| D10 | 用途初篩有說明 | 網站與開發測試分別以 1GB、2GB 記憶體作起點，完整虛擬機使用 KVM 條件，均可修改。 | [Portal](../XPayincus/client/src/views/PortalView.vue) · [catalogUX](../XPayincus/client/src/locales/catalogUX.ts) | 核對用途說明及限制，改用直接選規格。初篩不保證效能、延遲或特定節點可用。 |
| D11 | 使用者概覽待辦 | 顯示七日續費預估、差額、未付儲值、失敗任務及建立進度入口，依資料收合待辦。 | [Dashboard](../XPayincus/client/src/views/DashboardView.vue) | 比對新帳號、正常與到期不足的帳號。待辦入口要帶入對應條件，實例資料不齊時核對部分清單提示。 |
| D12 | 接續近期工作 | 可依釘選、近期與異常排序。釘選與近期記錄只在本機按帳號保留識別碼，再以目前授權清單取得名稱和連結。 | [Dashboard](../XPayincus/client/src/views/DashboardView.vue) · [useInstanceHistory](../XPayincus/client/src/composables/useInstanceHistory.ts) | 開啟實例後返回，測切帳號與移除實例。運行中可進終端。到期項目以 `renew=1` 開啟有權操作的續費預覽，不能自動下單。 |
| D13 | 可選管理首頁 | 保留使用者管理預設值。管理員可切換值班概覽、釘選一項，查看人工任務、工單、宿主、帳務、備份及更新。 | [Operations](../XPayincus/client/src/views/admin/OperationsView.vue) · [OperationsSummary](../XPayincus/client/src/components/admin/OperationsSummary.vue) · [admin](../XPayincus/client/src/router/admin.ts) | 測管理根路由、明確書籤與不同帳號。逐一令資料來源失敗。各卡範圍與更新時間分開，資料不保證同時取得。 |
| D14 | 訪客空閒預載 | 訪客只預備市場及登入。登入後才預備使用者頁面，省流量、極慢網路、離線或隱藏分頁會略過。 | [user](../XPayincus/client/src/router/user.ts) · [vite.config](../XPayincus/client/vite.config.ts) | 清除快取，量測首頁和第二次導航的請求及壓縮傳輸量，另核對雙端建置邊界。 |

## E　建立、實例操作與復原（12 項）

| 編號 | 需求 | 程式行為 | 主要檔案 | 驗收做法與範圍 |
| --- | --- | --- | --- | --- |
| E01 | 最後一步才建立 | 四步購買流程逐步顯示阻擋原因，最後重核規格與餘額，確認後才可送出，提交中停用操作。 | [InstanceCreate](../XPayincus/client/src/views/InstanceCreateView.vue) · [InstancePurchaseStepper](../XPayincus/client/src/components/instances/InstancePurchaseStepper.vue) | 測 Enter、連點、返回改方案和送出時斷線。第四步前應無建立請求，重試先核對原任務。 |
| E02 | 選購摘要隨空間調整 | 以容器寬度安排摘要。手機置底，38rem 起切到上方，68rem 起側列。 | [InstanceCreate](../XPayincus/client/src/views/InstanceCreateView.vue) · [InstancePurchaseStepper](../XPayincus/client/src/components/instances/InstancePurchaseStepper.vue) | 改地區、方案和週期，檢查價格同步。開關摘要與軟鍵盤後應回原欄位，檢查捲動區域。 |
| E03 | 標明不可選原因 | 方案標示售罄或未啟用，宿主列架構及可用資源，步驟提示先決條件、資源及映像載入問題。 | [InstanceCreate](../XPayincus/client/src/views/InstanceCreateView.vue) · [PlanSelector](../XPayincus/client/src/components/instance/PlanSelector.vue) · [HostSelector](../XPayincus/client/src/components/instance/HostSelector.vue) | 同時觸發兩種限制並逐一解除。僅能顯示 API 提供的選項及原因，已先被排除的映像未必有逐項說明。 |
| E04 | 卡片與清單操作一致 | 依實例區實際寬度呈現，1040px 起可切換並記住卡片或清單，窄區改用卡片。 | [Instances](../XPayincus/client/src/views/InstancesView.vue) | 跨越視窗 1023／1024px 及容器 1040px，核對選取、狀態、期限、詳情與常用操作。 |
| E05 | 批次費用及結果 | 區分本頁、符合及已選數量。計費預覽核對目標集合，列出成功、失敗、略過及待確認結果。 | [Instances](../XPayincus/client/src/views/InstancesView.vue) · [instanceUX](../XPayincus/client/src/utils/instanceUX.ts) · [BatchConfigModal](../XPayincus/client/src/components/host/BatchConfigModal.vue) | 跨頁選取後變更篩選，模擬部分成功。重試只包含明確失敗項，未知結果先查證，核對續費及退款總額。 |
| E06 | 電源狀態避免過期 | 按實例追蹤電源任務，詳情顯示最後查詢與待確認狀態，強制操作另分組。 | [Instances](../XPayincus/client/src/views/InstancesView.vue) · [InstanceDetail](../XPayincus/client/src/views/InstanceDetailView.vue) · [instanceUX](../XPayincus/client/src/utils/instanceUX.ts) | 在甲機重啟期間切到乙機，模擬查詢失敗及恢復。確認甲機回應不改寫乙機，強制操作仍需確認。 |
| E07 | 詳情常用與次級操作 | 頁首顯示狀態、終端與更多操作，窄屏可選分頁，網址保留分頁，地址可遮罩。 | [InstanceDetail](../XPayincus/client/src/views/InstanceDetailView.vue) · [InstanceInfoTab](../XPayincus/client/src/components/instance/InstanceInfoTab.vue) | 直橫切換後進終端、複製公開地址及查看到期日。重開指定分頁並核對無權限項目的處理。 |
| E08 | 終端依可用尺寸調整 | 兩個終端入口共用寬高、觸控與手動工具列判斷，容器改變時調整終端尺寸。 | [useTerminalLayout](../XPayincus/client/src/composables/useTerminalLayout.ts) · [Terminal](../XPayincus/client/src/views/TerminalView.vue) · [TerminalModal](../XPayincus/client/src/components/instance/TerminalModal.vue) | 在觸控筆電、平板外接鍵盤及分割視窗切換工具列，檢查工作階段不因縮放而重建。 |
| E09 | 短螢幕終端操作 | 工具列與工作區共同分配高度，按可用空間切換緊湊模式，保留輔助按鍵。 | [Terminal](../XPayincus/client/src/views/TerminalView.vue) · [TerminalAccessoryBar](../XPayincus/client/src/components/instance/TerminalAccessoryBar.vue) · [useTerminalLayout](../XPayincus/client/src/composables/useTerminalLayout.ts) | 在 667×375、844×390、1024×600 配合軟鍵盤測最後一行、Ctrl、Tab、Esc、貼上與退出全螢幕。 |
| E10 | 多行貼上確認 | 共用終端工作階段列，送出前再次比對目前分頁、目標及連線。換機或斷線會清掉待確認內容。 | [TerminalSessionBar](../XPayincus/client/src/components/terminal/TerminalSessionBar.vue) · [Terminal](../XPayincus/client/src/views/TerminalView.vue) · [TerminalModal](../XPayincus/client/src/components/instance/TerminalModal.vue) | 在兩入口貼入無副作用的多行測試文字，取消或切機後不得傳送，重連也不自動重送。 |
| E11 | 監控數字與缺口 | 監控提供可選取的時段及數值，依取樣區間辨別缺口，宿主狀態另外標示資料新鮮度。 | [MonitoringReading](../XPayincus/client/src/components/instances/MonitoringReading.vue) · [monitoringReadings](../XPayincus/client/src/utils/monitoringReadings.ts) · [AgentMonitoringPanel](../XPayincus/client/src/components/host/AgentMonitoringPanel.vue) · [HostStatus](../XPayincus/client/src/views/HostStatusView.vue) | 混合零流量、無取樣、延遲及斷線。以鍵盤和觸控讀值，核對單位、時間與折線缺口。 |
| E12 | 快照與備份還原 | 共用還原點摘要，列來源、目標、時間、容量、保留政策及狀態，完成後提供核對入口。 | [RecoveryPoint](../XPayincus/client/src/components/instances/RecoveryPoint.vue) · [BackupManager](../XPayincus/client/src/components/BackupManager.vue) · [SnapshotManager](../XPayincus/client/src/components/SnapshotManager.vue) | 以同名實例和同日兩份還原點測取消、失敗及重試，核對 ID、中斷提示及成功後驗證。 |

## F　付款、訂單與資金往來（12 項）

| 編號 | 需求 | 程式行為 | 主要檔案 | 驗收做法與範圍 |
| --- | --- | --- | --- | --- |
| F01 | 人工付款與驗款分開 | 關閉付款說明與查詢付款狀態是兩個操作。付款結果以訂單查詢為準。 | [ManualPaymentModal](../XPayincus/client/src/components/ManualPaymentModal.vue) · [RechargeOrderActions](../XPayincus/client/src/components/RechargeOrderActions.vue) | 先關閉再重開，不應因此變為已付。模擬等待、成功和驗款失敗，檢查按鈕與回饋。 |
| F02 | 外部付款後返回 | 保存原訂單的返回線索，返回後查詢狀態。回執顯示訂單、已知的應付金額與核對時間，未知時優先重新查證。 | [useRechargePayment](../XPayincus/client/src/composables/useRechargePayment.ts) · [RechargeOrderActions](../XPayincus/client/src/components/RechargeOrderActions.vue) · [Wallet](../XPayincus/client/src/views/WalletView.vue) | 在測試通道模擬關閉付款頁、返回、取消和延遲回傳。重新整理後比對訂單與錢包，檢查未自動再次付款。 |
| F03 | 易支付產品名預覽 | 只在易支付設定顯示字數、上限、預設規則和移除頭尾空白後的預覽。 | [PaymentProviders](../XPayincus/client/src/views/admin/PaymentProvidersView.vue) | 測空白、繁中、前後空格、上限及超長內容。重新開啟後與測試訂單比對，其他通道不顯示此欄。 |
| F04 | 通道啟用與設定完整度 | 分列啟用狀態、可判斷的缺漏、人工通道及更新時間。編輯時區分保留原設定與替換敏感欄位。 | [PaymentProviders](../XPayincus/client/src/views/admin/PaymentProvidersView.vue) | 檢查已啟用但缺欄位、舊型別與人工通道。關閉重開後保持遮罩，欄位齊全仍需獨立測試實際連線。 |
| F05 | 匯出筆數與時區 | 匯出使用全部符合條件的訂單，顯示總數、篩選摘要和 UTC 說明，支援取消與失敗重試。 | [Orders](../XPayincus/client/src/views/OrdersView.vue) · [user-order-query](../XPayincus/server/src/lib/user-order-query.ts) | 準備 51 筆跨頁資料，比對匯出資料列、篩選、建立時間和檔名。另測零筆、取消和逾時。 |
| F06 | 訂單與對帳往返 | 依交易來源和紀錄識別碼連至明細，訂單可回對帳及查日誌。來源頁次、日期和未送備註存在當次管理工作階段。 | [Billing](../XPayincus/client/src/views/admin/BillingView.vue) · [Orders](../XPayincus/client/src/views/admin/OrdersView.vue) · [billingReview](../XPayincus/client/src/stores/billingReview.ts) | 從差異開啟訂單並返回，核對頁次、日期與原草稿，切換帳號後應清空備註。 |
| F07 | 金額與方向 | 帳務金額使用共用格式，分別標示入帳、支出、退款、凍結或無變動。缺值顯示破折號。 | [BillingAmount](../XPayincus/client/src/components/BillingAmount.vue) · [formatters](../XPayincus/client/src/utils/formatters.ts) | 在錢包、訂單與對帳比對零、負數、小數、大額與退款，依 API 原始單位確認只轉換一次。 |
| F08 | 禮品卡時區 | 以操作員本機時間輸入並預覽 UTC。共用到期元件顯示當地時間及 UTC，留空代表無期限。 | [GiftCards](../XPayincus/client/src/views/admin/GiftCardsView.vue) · [GiftCardExpiry](../XPayincus/client/src/components/GiftCardExpiry.vue) · [giftCardExpiry](../XPayincus/client/src/utils/giftCardExpiry.ts) | 切換兩個時區核對同一瞬間，測夏令時間跳過的時刻與跨日，區分永久、停用及到期。 |
| F09 | 批次卡號的保留與清除 | 生成結果標示明碼範圍與預期、實際數量，檢查批次一致性後才允許下載，關閉或離開時清理。 | [GiftCards](../XPayincus/client/src/views/admin/GiftCardsView.vue) · [useGiftCardList](../XPayincus/client/src/composables/useGiftCardList.ts) | 用合成資料測 500 張及數量不符，核對下載筆數和複製失敗回饋。切頁、換帳號與返回不得露出前一批。 |
| F10 | 錢包明細可讀 | 交易編號可複製，明細可展開查費用、期限及過期原因，餘額讀取失敗顯示上次核對資訊。 | [Wallet](../XPayincus/client/src/views/WalletView.vue) · [BillingTabs](../XPayincus/client/src/components/BillingTabs.vue) · [BillingAmount](../XPayincus/client/src/components/BillingAmount.vue) | 在 320px 以繁中、英文檢查實付與狀態，展開全長編號、費用與過期時間，測複製遭拒。 |
| F11 | 實例轉移對象及撤回 | 送出前列實例、接收對象、費用與實例到期時間。可直達轉移紀錄，僅等待接受期間可撤回。 | [TransferModal](../XPayincus/client/src/components/instance/modals/TransferModal.vue) · [Transfers](../XPayincus/client/src/views/TransfersView.vue) | 測待接受、已撤回、已完成及失效連結。轉移申請本身無固定自動失效時間，須與實例到期區分。 |
| F12 | 提款雙端核對 | 共用提款 ID 和進度，區分送件、核准、處理、已付與失敗。管理端可核對付款證明，託管者頁面僅提示有無。 | [WithdrawalProgress](../XPayincus/client/src/components/WithdrawalProgress.vue) · [HostingWallet](../XPayincus/client/src/views/HostingWalletView.vue) · [HostingWithdrawals](../XPayincus/client/src/views/admin/HostingWithdrawalsView.vue) | 以同一筆申請跨角色逐步核對狀態，核准不能顯示為匯款完成。失敗時核對原因、退款時間及支援入口。 |

## G　管理、宿主與維運（12 項）

| 編號 | 需求 | 程式行為 | 主要檔案 | 驗收做法與範圍 |
| --- | --- | --- | --- | --- |
| G01 | 任務中心選宿主 | 管理摘要接受宿主 ID，亦可按名稱或地區分頁搜尋，結果列名稱、地區和 ID。詳情可帶入宿主。 | [OperationsSummary](../XPayincus/client/src/components/admin/OperationsSummary.vue) · [MyHostDetail](../XPayincus/client/src/views/resources/MyHostDetailView.vue) | 用兩台同名宿主測慢回應與快速切換。確認最後選擇、查詢時間正確，未授權帳號看不到摘要。 |
| G02 | 任務失敗可追查 | 任務詳情列出來源、目標、時間、進度及可取得的錯誤和請求編號。重試仍以伺服器允許的項目為限。 | [Tasks](../XPayincus/client/src/views/TasksView.vue) · [OperationsSummary](../XPayincus/client/src/components/admin/OperationsSummary.vue) | 開啟人工處理任務並回到實例。重試前檢查權限、失敗原因和狀態，亦測任務已移出原清單。 |
| G03 | 安裝目標及有效期 | 命令與短期認證預設遮罩，列出宿主及回連面板網址。到期後隱藏並停用複製，換目標或重新生成會清除舊值。 | [HostInstallFields](../XPayincus/client/src/components/host/HostInstallFields.vue) · [useHostInstallDetails](../XPayincus/client/src/composables/useHostInstallDetails.ts) · [HostInfoTab](../XPayincus/client/src/components/host/HostInfoTab.vue) | 在隔離資料測更換網域、換機、過期、重新產生和拒絕剪貼簿權限。提示不得包含完整命令或認證內容。 |
| G04 | 宿主及 Agent 狀態 | 清單標明宿主狀態及查詢時間。詳情和任務摘要共用 Agent 判讀，另列最後心跳與成功查詢時間，查詢失敗留舊資料提示。 | [MyHosts](../XPayincus/client/src/views/resources/MyHostsView.vue) · [HostInfoTab](../XPayincus/client/src/components/host/HostInfoTab.vue) · [OperationsSummary](../XPayincus/client/src/components/admin/OperationsSummary.vue) · [agent-status](../XPayincus/client/src/components/host/agent-status.ts) | 模擬心跳正常但查詢失敗及後續恢復。查詢失敗不可直接當作離線，舊資料不可用來發起升級。 |
| G05 | 宿主分頁可直達 | 資訊與實例置前。窄屏改用完整選單，網址帶入分頁，依權限排除隱藏項目。 | [MyHostDetail](../XPayincus/client/src/views/resources/MyHostDetailView.vue) | 360、820px 逐項選取、重新整理及返回。打開隱藏分頁應回到有效頁，取消離頁後選單仍與內容一致。 |
| G06 | 批次失敗與退款明細 | 批量設定失敗、刪除退款及兌換碼支援窄屏逐筆閱讀。長識別碼可換行，退款保留總額。 | [BatchConfigModal](../XPayincus/client/src/components/host/BatchConfigModal.vue) · [HostInstancesTab](../XPayincus/client/src/components/host/HostInstancesTab.vue) · [HostRedeemCodesTab](../XPayincus/client/src/components/host/HostRedeemCodesTab.vue) | 在 320px 用 50 筆混合結果檢查長名稱、原因、識別碼複製及退款加總，平板再測各欄。 |
| G07 | 套餐與宿主變更摘要 | 按欄比對前後值與作用範圍，探針網址僅提示有變動，離頁前確認，驗證錯誤移至對應欄位。 | [PackageForm](../XPayincus/client/src/views/resources/PackageFormView.vue) · [MyHostConfigTab](../XPayincus/client/src/components/host/MyHostConfigTab.vue) · [FormChangeSummary](../XPayincus/client/src/components/FormChangeSummary.vue) · [useFormChanges](../XPayincus/client/src/composables/useFormChanges.ts) | 只改一欄，確認僅列一項。快速切換兩個套餐、取消離頁及儲存失敗，核對草稿、焦點和目標。 |
| G08 | 系統設定保留修改 | 設定頁以載入值比對修改數和最近儲存時間。分組儲存後只更新對應基準，離頁及重整前提醒。 | [SystemConfig](../XPayincus/client/src/views/admin/SystemConfigView.vue) · [AdminApp](../XPayincus/client/src/admin/AdminApp.vue) | 改郵件設定後切品牌，分別取消或放棄，再測重整與登出。核對請求未附其他區草稿，敏感值未寫入長期儲存。 |
| G09 | 更新核對順序 | 依版本、可用套件、管理權限及部署模式顯示備份、預檢、執行位置和完成後驗證。近期失敗任務引導查看歷程。 | [SystemUpdate](../XPayincus/client/src/views/admin/SystemUpdateView.vue) · [test-system-update-container-guards](../XPayincus/server/scripts/test-system-update-container-guards.ts) | 分別模擬最新、缺包、查詢失敗、無權限及 Compose。容器部署不得顯示原生更新或回滾操作，失敗不自動重跑。 |
| G10 | 備份的復原證據 | 逐檔區分已建立、本頁請求下載、離線驗證結果與演練結果。提供同版工具、校驗檔及操作說明。 | [PanelBackups](../XPayincus/client/src/views/admin/PanelBackupsView.vue) · [PANEL_BACKUP.md](../XPayincus/deploy/compose/PANEL_BACKUP.md) | 測空檔、舊檔與無演練紀錄。下載請求不能證明本機存檔。驗證與演練以可信隔離主機上的實際結果為準。 |
| G11 | 統計口徑與明細 | 趨勢搭配單位、時區、更新時間和可展開資料表。儲值趨勢帶日期區間進訂單，其他指標連到相關清單。 | [Statistics](../XPayincus/client/src/views/admin/StatisticsView.vue) · [Orders](../XPayincus/client/src/views/admin/OrdersView.vue) | 核對日界、月界、真零及空序列。只有支援對應日期條件的入口可直接還原同一區間。 |
| G12 | 搜尋設定入口 | 設定目錄可按區名及別名搜尋，連回既有路由，標出權限設定的唯讀狀態並定位標題。 | [SystemConfig](../XPayincus/client/src/views/admin/SystemConfigView.vue) · [admin](../XPayincus/client/src/router/admin.ts) | 搜尋付款、易支付、註冊、代理與通知。以不同權限核對目的地、標題焦點和可編輯範圍。 |

## H　帳號、支援與回歸驗收（10 項）

| 編號 | 需求 | 程式行為 | 主要檔案 | 驗收做法與範圍 |
| --- | --- | --- | --- | --- |
| H01 | 帳號區塊索引 | 窄屏頁首先列索引，桌面側列固定。由網址片段定位並移動焦點，未完成的雙因素設定另提示。 | [Profile](../XPayincus/client/src/views/ProfileView.vue) · [TwoFactorSection](../XPayincus/client/src/components/profile/TwoFactorSection.vue) | 開啟 SSH 和通知設定連結，再測重新整理與返回。管理員頁面不應列出使用者 SSH 區塊。 |
| H02 | 工單定位與返回 | 通知優先定位指定回覆，找不到時移至已載入的最近他人回覆。依工單暫存文字和檔案，失敗縮圖可單獨重讀。 | [Tickets](../XPayincus/client/src/views/TicketsView.vue) · [Inbox](../XPayincus/client/src/views/InboxView.vue) · [NotificationBell](../XPayincus/client/src/components/NotificationBell.vue) | 測通知跳轉、失效連結、返回原列和傳圖失敗。回覆與檔案同次提交，重試前先查原訊息。最近回覆無法證明為最後未讀。 |
| H03 | 公告與燈箱分層關閉 | 區分本次關閉、今日略過及隱藏該版公告。燈箱與公告分層處理 Esc，支援重新開啟。 | [PopupAnnouncementModal](../XPayincus/client/src/components/PopupAnnouncementModal.vue) · [AppLayout](../XPayincus/client/src/components/layout/AppLayout.vue) | 開燈箱後按一次 Esc，應保留公告。再測重整、跨日、版本變更及重新查看。 |
| H04 | 說明文章連到工單 | 文章可標示問題是否解決、查看相關文章或求助。新工單帶入可修改的標題及公開文章連結，無工單入口時顯示可用聯絡方式。 | [Help](../XPayincus/client/src/views/HelpView.vue) · [Tickets](../XPayincus/client/src/views/TicketsView.vue) | 未登入先閱讀，登入後回文章，檢查帶入內容未覆蓋自填文字。尚未確認前不得送出工單。 |
| H05 | 繁中與原語言回退 | 繁中條款明示使用簡中原文。文件站提供繁中操作指南，驗證及登入安全等郵件有三語文案，其餘沿用原語言提示。 | [TermsOfServiceModal](../XPayincus/client/src/components/TermsOfServiceModal.vue) · [index.md](../XPayincus/docs-site/docs/tw/index.md) · [mail-language](../XPayincus/server/src/lib/mail-language.ts) | 切換繁中、簡中和英文比對條款、指南與測試郵件。繁中指南涵蓋主要操作，條款完整翻譯仍須另行核准。 |
| H06 | 品牌、語言及分享資訊 | 以站點設定及預設品牌取得標題和圖示，公開頁更新分享資訊。管理端建置移除公開分享標籤並禁止索引。 | [useBrand](../XPayincus/client/src/composables/useBrand.ts) · [usePageSeo](../XPayincus/client/src/composables/usePageSeo.ts) · [vite.config](../XPayincus/client/vite.config.ts) · [index.html](../XPayincus/client/index.html) | 分別檢查兩端建置後 HTML 和載入後的標題、語言、圖示及索引規則。靜態預設與執行時租戶設定分別核對。 |
| H07 | 窄屏文件、郵件與命令 | 文件保留可複製的程式區塊，郵件允許欄位堆疊及長值換行，Compose 選單說明操作主機及返回方式。 | [style.css](../XPayincus/docs-site/docs/.vitepress/theme/style.css) · [mailer](../XPayincus/server/src/lib/mailer.ts) · [panel.sh](../XPayincus/deploy/compose/panel.sh) | 測 720px 文件、320px 郵件及 80×24、40×20 字元終端。僅核對選單與複製，區分面板和宿主指令。 |
| H08 | 錯誤網址的安全退路 | 依登入身分選擇工作區，只接受可解析且角色允許的上一頁。公開說明依入口與站點設定顯示。 | [NotFound](../XPayincus/client/src/views/NotFoundView.vue) · [user](../XPayincus/client/src/router/user.ts) · [admin](../XPayincus/client/src/router/admin.ts) | 訪客、一般使用者及管理員各開不存在的網址，測同站上一頁、外部來源及重複返回，檢查無循環或跨端登出。 |
| H09 | 可重複的介面回歸 | 瀏覽器腳本讀取兩端建置檔，使用合成資料及攔截請求，涵蓋八個入口、視窗矩陣、鍵盤、語系和主題。 | [test-interface.mjs](../XPayincus/client/scripts/test-interface.mjs) · [test-frontend-route-guards](../XPayincus/server/scripts/test-frontend-route-guards.ts) · [test-frontend-dist-boundary-guards](../XPayincus/server/scripts/test-frontend-dist-boundary-guards.ts) | 依下方清單重跑並保存版本、角色、尺寸、資料、斷言及結果。腳本存在不代表此次已實測。 |
| H10 | 離線與舊版資源恢復 | 區分離線、已連線及介面更新。只有初次啟動的舊資源失敗允許受限自動重載，已掛載頁面由使用者決定刷新。 | [ConnectionNotice](../XPayincus/client/src/components/ConnectionNotice.vue) · [RouteErrorBoundary](../XPayincus/client/src/components/RouteErrorBoundary.vue) · [staleAssetRecovery](../XPayincus/client/src/utils/staleAssetRecovery.ts) | 在付款返回、目錄與工單編輯時斷線再恢復。檢查交易不自動重送、草稿留在可用頁面、更新不循環。 |

## 重跑介面回歸

在 [XPayincus](../XPayincus) 目錄依序執行本機檢查。瀏覽器腳本需要可用的 Chromium 和 `playwright-core`。若套件位於另一個專案，以 `UI_MODULES` 指向該專案的根目錄。瀏覽器執行檔可指定 `UI_CHROME`，雙端建置輸出可指定 `UI_DIST`。

```sh
pnpm --filter client type-check
pnpm --filter server test:frontend-route-guards
pnpm --filter server test:frontend-i18n-keys
pnpm --filter server test:i18n-message-compile-guards
pnpm build:client
pnpm --filter server test:frontend-dist-boundary-guards
node client/scripts/test-interface.mjs
```

[瀏覽器腳本](../XPayincus/client/scripts/test-interface.mjs) 預設包含兩端。若指定 `UI_ENTRY=user` 或 `UI_ENTRY=admin`，應分別記錄結果。首頁與使用者概覽走完整尺寸矩陣，其他入口採各自指定的尺寸與操作。

| 角色 | 入口 | 主要觀察項目 |
| --- | --- | --- |
| 訪客 | 首頁、市場、登入 | 目錄失敗與重試、規格條件、登入標籤焦點及輸入字級 |
| 使用者 | 概覽、訂單 | 餘額失敗、抽屜與搜尋快捷鍵、通知高度、連線與篩選狀態 |
| 管理員 | 操作日誌、託管提款、品牌設定 | 日誌條件、跨頁審核、確認框焦點與背景隔離、未儲存修改 |

瀏覽器腳本以攔截請求的方式提供資料，適合核對畫面與使用者操作。後端授權、實際入帳、宿主安裝、升級、還原及離線工具結果須分開保留驗收紀錄。
