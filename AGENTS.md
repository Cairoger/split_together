# SplitTogether 開發指南

## 1. 專案用途與入口

SplitTogether 是供朋友聚餐、群組消費、還款及個人餐費記錄使用的
Flutter App。主要使用平台為 Android，開發環境以 Windows PowerShell
為主。

介面、提示、文件及交付報告使用繁體中文（台灣）。

主要使用情境是每餐出席者與先付的人都可能不同。使用者應能在
不建立群組、不登入帳戶的情況下完成聚餐分帳。

### 1.1 開始閱讀的位置

| 工作內容 | 優先檢查 |
|---|---|
| 啟動、初始化及狀態 | `lib/main.dart`、`lib/app.dart`、`lib/state.dart` |
| 導覽、首頁及設定 | `lib/screens/home_screen.dart` |
| 共用主題與元件 | `lib/app_theme.dart`、`lib/ui.dart`、`lib/warm_ui.dart` |
| 金額、分攤、餘額及結算 | `lib/domain.dart` |
| 聚餐模型、找零與分享文字 | `lib/quick_meal.dart` |
| 聚餐表單及付款輸入 | `lib/screens/quick_meal_screen.dart`、`lib/screens/quick_meal_cash.dart` |
| 聚餐結果、紀錄及教學 | `lib/screens/quick_meal_result_screen.dart` |
| 聚餐編輯及刪除 | `lib/screens/quick_meal_changes.dart`、`lib/screens/quick_meal_delete.dart` |
| 逐步計算解析 | `lib/meal_calculation.dart` |
| 收付款標記、頭像及常用組合 | `lib/meal_extras.dart`、`lib/screens/meal_progress.dart`、`lib/screens/avatar_picker.dart`、`lib/screens/meal_presets_screen.dart` |
| 聚餐文字及圖片分享 | `lib/meal_share.dart`、`lib/screens/meal_image_screen.dart` |
| 個人支出 | `lib/screens/personal_expenses_view.dart`、`lib/domain.dart` |
| 群組及消費 | `lib/screens/group_screens.dart`、`lib/screens/expense_screens.dart` |
| 自訂分攤及個人加點 | `lib/screens/expense_split_controls.dart`、`lib/screens/expense_additions.dart` |
| 群組結算及還款 | `lib/screens/settlement_screen.dart`、`lib/data/repository.dart` |
| 常用朋友及銀行 | `lib/screens/friends_screen.dart`、`lib/screens/bank_screen.dart`、`lib/bank_apps.dart`、`lib/bank_launcher.dart` |
| 收款帳號加密 | `lib/data/account_cipher.dart` |
| 儲存介面與商業驗證 | `lib/data/repository.dart` |
| SQLite 與記憶體實作 | `lib/data/sqlite_repository.dart`、`lib/data/memory_repository.dart` |
| 資料庫遷移 | `lib/data/schema.dart` |
| 備份格式與白名單 | `lib/data/ledger_backup.dart`、`lib/data/meal_extras_codec.dart` |
| 本機檔案備份與還原 | `lib/screens/backup_screen.dart`、`lib/services/ledger_backup_service.dart`、`lib/services/backup_file_picker.dart` |
| Android 原生整合 | `android/app/src/main/AndroidManifest.xml`、`android/app/src/main/kotlin/` |
| Android 建置設定 | `android/app/build.gradle.kts` |
| 套件與版本 | `pubspec.yaml`、`pubspec.lock` |
| 自動驗證與 Preview | `.github/workflows/android-preview.yml` |

檔案位置若有變動，以目前工作區搜尋結果為準。

### 1.2 專案文件

- [README](README.md) 說明使用方式、功能及備份操作。
- [畫面清單](docs/ui-screens.md) 協助定位畫面與相關入口。
- [Android 正式簽章](docs/android-release-signing.md) 說明經授權後的簽章與更新驗證流程。
- [歷史開發進度](docs/PROGRESS.md) 供追查過往決策與驗收紀錄。
- [歷史 UI 盤點](docs/ui-28-41.md) 供追查當時需求及修改背景。

歷史文件中的版本、測試數量、完成狀態和建置結果只適用於當時。
接到新任務時，重新核對工作區、程式、測試及設定。

程式用來確認目前行為。使用者明確訂定的限制仍須遵守。
發現兩者衝突時列出證據及影響，不能自行取消限制。

---

## 2. 不能破壞的行為

### 2.1 金額與結算

- 金額維持整數最小貨幣單位，以分計算。
- 使用既有 Money、SplitService、BalanceService、
  SettlementService 和 QuickMeal 模型。
- 金額計算不得改用浮點數。
- 每筆消費的所有分攤金額加總必須等於帳單總額。
- 所有成員的結算餘額加總必須為零。
- 依原建議模擬完成所有轉帳後，每人的剩餘餘額必須為零。
- 保留既有尾差規則及穩定 ID 排序。
- 顯示順序、改名或更換頭像不得改變金額。
- UI、分享及計算說明共用既有結算結果，不另外建立結算算法。

### 2.2 快速聚餐

- 新餐從空白出席名單與空白付款人開始。
- 至少兩位出席者，付款人及找零領取人必須是本餐出席者。
- 本人以 quickMealSelfId 辨認。朋友及臨時參與者使用各自 ID，
  不因姓名相同而合併。
- 帶入上次出席者或常用組合必須由使用者主動操作。
- 帶入名單不得覆蓋本餐原有選擇，亦不得帶入舊付款、
  找零或帳單金額。
- 單一付款人沿用全額付款捷徑。多人付款才分別輸入交付金額。
- 平分依帳單總額計算，交付總額扣除找零必須等於帳單總額。
- 找零可由未付款的出席者領取。
- 實際墊付等於交付減去收到的找零，允許負值。
- 取消出席時同步處理其付款與找零。會改變已填金額時先提示影響。
- 未填妥、交付不足或找零分配不符時不得儲存。
- 保留防連點、疑似重複提醒及未儲存草稿離開確認。
- 每餐獨立儲存，不得混入其他餐或群組的欠款。
- 寫入失敗時保留輸入，重試使用同一筆草稿 ID。
- 寫入成功但重新讀取失敗時只重讀，不再次寫入。

### 2.3 歷史、編輯與收付款追蹤

- 編輯更新原聚餐 ID，保留建立時間及歷史人員資料。
- 帳單總額及出席者 ID 不變時，沿用原份額及尾差。
- 保留使用者指定的用餐日，日期與建立時間分開處理。
- 遇到編輯衝突不得以舊草稿覆蓋新版。
- 收付款標記必須由使用者明確操作，可取消。
- 標記只影響本機追蹤進度，不改變原分攤、原轉帳建議、
  群組還款或個人支出。
- 編輯後保留仍符合原轉帳的標記。無法對應的舊標記留待核對，
  不得自動套用到不同對象或金額。
- 刪除聚餐需確認選定的 ID，提示連動餐費及標記的影響。
  不得撤回既有分享或操作實際款項。

### 2.4 我的支出

- 只有使用者明確選擇記帳才新增個人餐費。
- 使用原聚餐已保存的本人實際分攤金額。
- 不使用整桌金額、代墊金額、應收、應付或找零金額代替。
- 同一餐只記一次，按用餐日期歸入月份。
- 本人未參與或份額為零時不得記入。
- 移除個人支出不得刪除原聚餐。
- 編輯已記帳聚餐時同步更新原份額，不新增重複支出。
- 還款及收付款標記不得另外產生收入或支出。

### 2.5 群組帳本

- 保留平分、按份數分、百分比、指定金額及個人加點。
- 不同分攤方式的草稿彼此獨立。
- 百分比使用整數基點。合計不等於 100% 時不得儲存。
- 保留兩人互補、多人獨立調整及現有尾差行為。
- 群組付款人可以不參與該筆消費分攤。
- 保留已停用成員的歷史紀錄與原份額。
- 還款以實際登記金額更新餘額，依最新餘額重新產生建議。
- 個人餘額歸零不代表全組結清。
- 未全組結清前不得封存。封存帳本維持唯讀及可解除封存。
- 還款不得改變消費分類統計。
- 群組間的應收及應付分別計算，不跨群組抵銷。

### 2.6 本機資料與備份

- 保持離線可用，不自行加入雲端、登入、同步或背景上傳。
- SQLite 與記憶體儲存實作應有一致的業務結果。
- 多筆相關寫入使用交易，失敗必須回滾。
- 資料庫結構版本與備份格式版本分開管理。
- 不得藉由刪除資料庫、清除 App 資料或解除安裝解決問題。
- 備份使用既有版本化 JSON、欄位白名單及完整性驗證。
- 保留所有原本支援的舊備份讀取能力。
- 備份需要保留歷史分帳所需的 ID、日期、金額、關聯、
  封存狀態及已支援的聚餐附加資料。
- 排除專用銀行收款欄位、帳號密文、末四碼、金鑰、
  權杖及裝置專用偏好。
- 還原前驗證大小、版本、完整性、金額與關聯。
- 只允許還原到空帳本，寫入交易內必須再次檢查。
- 不自動合併或覆蓋既有帳目。
- 變更資料格式前先提出相容性方案、遷移測試及回復方式。

### 2.7 銀行、分享及隱私

- 銀行選擇使用內建名單，僅保存使用者主動選擇的偏好。
- 不掃描、列舉或批次預先探測已安裝 App。
- 不新增 QUERY_ALL_PACKAGES、聯絡人或廣泛儲存權限。
- 只有使用者按下開啟，才嘗試啟動其指定的銀行。
- 開啟失敗時保留原資訊，提供手動複製或切換銀行的選擇。
- 開啟銀行、複製、預覽及分享不得自動付款、標記已付或登記還款。
- 專用收款帳號沿用現有加密、遮罩及明確操作後的敏感複製流程。
- 分帳文字、圖片及一般提醒不得包含銀行收款資料、
  私人備註或個人記帳狀態。
- 圖片分享維持指定檔案的暫時讀取授權。
- 不自動傳送訊息，不追蹤分享對象。
- 測試使用假資料及模擬原生呼叫，不登入銀行或實際轉帳。

### 2.8 UI 與無障礙

- 沿用現有 Material 3 主題、LedgerAmount、共用元件及動效。
- 支援明亮與黑暗模式。
- 應收、應付、錯誤及選取狀態須有文字或可辨識的圖示。
- 保留 TalkBack 語意、鍵盤操作、焦點、游標及返回行為。
- Android 操作目標至少 48 dp。
- 修改表單後檢查 320 × 540 dp、160% 字體、鍵盤開啟、
  長姓名及長金額。
- 動效沿用 WarmMotion，遵守 disableAnimations 或 reduceMotion。
- 動畫不得延遲驗證、重複寫入、攔截隱藏區域的點擊或焦點。
- 範例教學不建立真實帳目、不開銀行、不分享。
  只允許保存既有教學完成偏好。

---

## 3. 開工前檢查

### 3.1 先辨認任務類型

- 只檢查、分析、討論或提供草稿時，保持唯讀。
  不執行會寫入專案、產物或快取的操作。
- 明確要求實作時，核對現況後直接處理授權範圍。
- 需求已完整實作時，只驗證並回報證據。
- 部分完成時只補缺口，不重寫已完成的功能。
- 有多項需求時，先依風險與相依關係分批處理。

### 3.2 核對工作區

從實際 Git 專案根目錄開始。先確認有 `pubspec.yaml`、`lib/`
及 `test/`，不要將 Flutter SDK、其他工作副本或舊驗收目錄
當成正式專案。

執行以下唯讀檢查。

```powershell
git rev-parse --show-toplevel
git status --short --branch
git branch --show-current
git log -5 --oneline
git diff --stat
git diff --cached --stat
```

接著檢查任務相關的 `git diff`、`git diff --cached` 與未追蹤檔案。
避免輸出機密內容。

閱讀根目錄及目標路徑適用的 `AGENTS.md`、
`AGENTS.override.md`，再核對 README、相關實作、測試及設定。

- 保留既有修改及暫存內容，不擅自切換分支、重設或清理。
- 不使用 `git add -A` 將無關內容一起納入。
- 同一檔案有既有修改時，只編輯可安全分離的區段。
- 無法安全分離時，停止受影響部分並回報。
- 不把本機遠端追蹤分支當成已即時核對的 GitHub 狀態。
- 不為了解決環境問題擅自降級 Flutter、Kotlin、Gradle 或套件。

### 3.3 確認修改範圍

重要任務開工前，簡短列出下列內容。

1. 已完成、部分完成、尚未完成及未驗證的項目。
2. 對應的程式、測試或歷史 Commit。
3. 預計修改的檔案及驗收方式。
4. 可能影響既有資料、金額或使用者流程的風險。

一般且可逆的細節可自行合理決定，完成後說明假設。
沒有高風險取捨時，不必停下等待形式上的計畫確認。

---

## 4. 常用指令與驗收方式

### 4.1 環境

Flutter 指令從包含 `pubspec.yaml` 的專案根目錄執行。

```powershell
Get-Command flutter, dart
flutter --version
```

需要 Android 原生驗證時，先確認 Java、Android SDK 及
Gradle Wrapper 可用。

```powershell
Get-Command java -ErrorAction SilentlyContinue
flutter doctor -v
```

環境有問題時先辨認原因。不要直接修改全域設定。
SDK 及 CI 版本以 `pubspec.yaml`、鎖定檔和目前工作流程為準。

### 4.2 開發驗證

修復 Bug 時，優先使用最小案例重現問題，補上會捕捉該問題的
回歸測試，再修改程式並重跑。

每批先跑直接相關的測試。以下指令依實際修改範圍選用。

```powershell
# 核心金額與結算
flutter test test/unit/domain_test.dart
flutter test test/unit/quick_meal_cash_test.dart
flutter test test/unit/meal_calculation_test.dart

# 聚餐表單、編輯及結果
flutter test test/quick_meal_widget_test.dart
flutter test test/quick_meal_edit_form_test.dart
flutter test test/quick_meal_result_ui_test.dart
flutter test test/data/quick_meal_edit_test.dart

# 收付款追蹤、個人支出與常用組合
flutter test test/data/meal_extras_test.dart
flutter test test/meal_progress_ui_test.dart
flutter test test/data/personal_expenses_test.dart
flutter test test/quick_meal_change_expense_test.dart
flutter test test/meal_preset_ui_test.dart

# 群組消費及還款
flutter test test/expense_split_form_test.dart
flutter test test/data/repository_test.dart
flutter test test/repayment_correction_test.dart

# 舊備份、交易及資料還原
flutter test test/data/ledger_backup_test.dart
flutter test test/data/backup_restore_test.dart
flutter test test/file_backup_workflow_test.dart

# 銀行、圖片分享及 UI
flutter test test/bank_workflow_test.dart
flutter test test/meal_image_test.dart
flutter test test/ui_accessibility_test.dart
flutter test test/quick_meal_payer_motion_test.dart
```

每次完成程式開發後，在專案根目錄執行完整驗證。

```powershell
flutter analyze
flutter test
git diff --check
git status --short --branch
```

若需對照 CI 的鎖定相依套件流程，可使用下列指令。

```powershell
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
```

不得為通過驗證而刪除有效測試、放寬正確斷言、忽略錯誤，
或將未執行的測試列為通過。

### 4.3 Android 原生驗證

修改 Kotlin、Manifest、原生分享或平台通道時，
Flutter 測試無法單獨證明 Android 原生整合可正常使用。

確認本機 Java 及 Android SDK 環境後，可在 `android/` 目錄執行
下列非打包檢查。

```powershell
.\gradlew.bat :app:compileDebugKotlin
.\gradlew.bat :app:processDebugMainManifest
```

若使用離線快取，可加上 `--offline`。
缺少快取時須如實回報環境限制。

涉及銀行或檔案權限時檢查合併後的 Manifest。
涉及原生操作時，若有可用的乾淨測試環境，再用假資料驗證。

一般 Debug、CI Preview 與正式版需分開辨認。
一般 Debug 可能與正式版使用相同套件 ID，不可直接拿使用者
手機進行覆蓋測試。

沒有明確打包要求時，不自行產出正式 APK。

### 4.4 固定回歸案例

依修改範圍執行下列案例。修改共用分帳、儲存或備份流程時，
須核對所有受影響的案例。

| 情境 | 必須符合的結果 |
|---|---|
| 四人平分 1,200 元，一人先付 | 每人 300 元，另外三人各轉 300 元 |
| 三人平分 1,000 元 | 333.34、333.33、333.33，合計 1,000 |
| 四人平分 2,196 元，A 交 600、B 交 1,600 | 每人 549 元，應找 4 元 |
| B 拿全部找零 | A 應收 51 元，B 應收 1,047 元 |
| A 拿全部找零 | A 應收 47 元，B 應收 1,051 元 |
| A、B 各拿 2 元 | A 應收 49 元，B 應收 1,049 元 |
| 未付款的 C 拿 4 元 | C 應付 553 元 |
| 上述四人餐記入本人支出 | 只記本人份額 549 元 |
| 三人分 915 元，交付 450、330、135 | 每人 305 元，第三人依建議轉出 145 及 25 元 |
| 本人未出席 | 顯示未參與，保留整桌清單，不提供個人記帳 |
| 應收 900 元，手動確認兩筆各 300 元 | 已收到 600 元，尚有 300 元，原分攤不變 |
| 四人消費 1,200 元，一人加點 200 元 | 加點者 450 元，其餘各 250 元 |
| 群組百分比合計 105% | 顯示超出 5%，保留輸入並禁止儲存 |
| 群組應付 300 元，登記實付 100 元 | 餘額剩 200 元，建議依最新餘額重算 |
| 舊備份匯入空帳本 | 保留原 ID、份額、日期、還款及既有記帳狀態 |
| 非空帳本或還原交易失敗 | 不覆蓋既有資料，不留下部分匯入結果 |
| 開銀行、分享或取消分享 | 不自動新增收付款、還款或個人支出 |

新功能若增加長期行為，補上可重現的測試及必要文件。
不要把本次通過的測試總數寫成下次驗收門檻。

---

## 5. 修改權限與交付格式

### 5.1 可自行完成

收到明確實作需求後，可在授權範圍內自行完成下列工作。

- 查閱相關程式、測試、設定、文件與 Git 歷史。
- 修復已確認的 Bug。
- 補齊缺漏功能及必要的回歸測試。
- 調整需求範圍內的 UI、文案、無障礙及既有元件。
- 進行不改變外部行為的小型整理。
- 更新直接受修改影響的文件。
- 執行必要的本機驗證與失敗原因排查。

只修改本次需求必要的部分。
發現無關問題時另列建議，不自行開始下一項功能。

### 5.2 必須先取得使用者確認

本次任務尚未明確授權下列事項時，先說明原因、影響、
建議方案、替代方式及回復方法，取得確認後才執行。

- 改變分攤、尾差、找零、結算或還款規則。
- 刪除、覆蓋、批次重算或不可逆修改既有使用者資料。
- 改變資料庫結構、備份格式或原有讀取相容性。
- 增加敏感權限、資料蒐集、外部傳輸或雲端服務。
- 修改銀行整合的隱私範圍及帳號保護方式。
- 引入非必要套件、升降級 SDK 或修改核心建置環境。
- 改變套件 ID、簽章、正式金鑰、Preview 分離方式或版本號。
- 操作使用者實體手機上的安裝、資料或帳本。
- 建立 Git commit、推送 GitHub、手動觸發遠端 CI。
- 建立正式 APK、建立 Release、對外發佈或部署。

只暫停依賴該決策的部分，其餘已授權且可獨立完成的工作繼續進行。

### 5.3 Git 與機密

- 預設將修改留在本機，等待使用者確認。
- 本機提交、推送及發版為不同操作，各自遵守使用者授權範圍。
- 不提交或上傳密碼、API Key、權杖、簽章金鑰、實際銀行資料、
  真實帳本或含有機密的設定檔。
- 不輸出金鑰設定內容，不要求使用者將密碼貼入聊天。
- 不使用強制推送，包括 --force、-f、--force-with-lease。
- 不擅自重設分支、清除工作區、刪除既有修改或改寫遠端歷史。
- 測試失敗、必要驗證未完成或存在無法隔離的修改時不得推送。
- 收到提交授權後，只暫存本次相關檔案或可安全隔離的修改。

提交前執行下列檢查。

```powershell
git diff --cached --stat
git diff --cached
git diff --cached --check
git status --short
```

確認暫存內容與已驗證版本一致，沒有無關檔案及機密，
再建立清楚描述修改目的的 Commit。

推送前確認目標分支、遠端及待推送的所有提交。
推送至 main 可能觸發 Preview 建置及 artifact 上傳，
應在執行前說明。

推送遭拒時保留遠端歷史，回報原因。
整合其他變更後須重新驗證。

### 5.4 完成後回報

使用繁體中文，依任務規模提供以下資訊。

1. 開工時的分支、工作區狀態及原有功能。
2. 已完成、補強、保留及未完成項目。
3. 實際修改的檔案及原因。
4. 重要假設、產品行為或相容性影響。
5. 執行過的指令、測試結果、失敗項目及原因。
6. Android 手機可重現的驗收步驟。
7. 尚未驗證的項目、剩餘風險及必要的回復方法。
8. 最終 Git 狀態及提交、推送、發版狀態。
   有建立 Commit 時附上實際 SHA。

驗證結果須分開列明。

- 靜態分析
- 單元測試
- Widget 測試
- SQLite、遷移及備份測試
- Android 原生編譯或 APK 建置
- Android 模擬器
- Android 實體手機

未執行的項目明確標示未驗證。
Widget 測試、模擬器及編譯成功均不能代替 Android 實機驗收。

只讀任務則回報檢查依據、發現、建議及未驗證項目，
並確認沒有修改檔案。
