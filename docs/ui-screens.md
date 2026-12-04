# SplitTogether 畫面清單

四個底部導覽目的地共用同一個首頁路由。以下列出實際可開啟的頁面與操作層，包含平台提供的選擇器。

| 入口 | 畫面與主要操作 | 子頁、選單與狀態 |
| --- | --- | --- |
| 聚餐 | 開始聚餐分帳、最近三餐、全部聚餐紀錄 | 首次可試範例，完整紀錄可依出席姓名、整桌金額和日期篩選 |
| 快速聚餐 | 帳單、出席者、付款人、找零、分攤預覽與儲存 | 已選名單、帶入上次出席者、只加入這餐／新增常用朋友；單人全付、多人交付、找零不足或超分、多人付款教學、貼上金額、鍵盤換欄、寫入失敗重試、查看衝突最新版、寫入成功後重新讀取 |
| 聚餐結果與紀錄 | 本人應付／應收對象、分享或開啟轉帳 App、記入／取消我的支出 | 歷史重開、複製清單、展開完整分攤與轉帳、複製收款帳號；編輯帶入原單、預覽與確認更新。系統分享由使用者選 App |
| 分帳教學 | 範例輸入、範例結果、略過及開始真實聚餐 | 首頁依已看過範例結果的偏好顯示；設定可重看。示意轉帳按鈕停用 |
| 群組 | 新增消費、群組淨餘額、跨群組統計、使用中／已封存清單、建立／編輯群組、群組明細 | 群組選單可編輯、封存或解除封存；明細有群組消費、分類統計、成員及智慧結算入口 |
| 群組成員 | 成員管理、新增成員、連結常用朋友 | 成員選單可改名、連結或停用；底部選單支援輸入姓名、搜尋朋友及選填收款資料；停用前確認 |
| 消費 | 新增／編輯表單、明細 | 平分、份數、百分比、指定金額；重設勾選成員份數、份數與百分比精確輸入對話框；更多資料含日期選擇器、分類及備註；刪除前確認 |
| 智慧結算與還款 | 還款建議、成員餘額、還款紀錄、登記還款 | 選付款與收款成員、日期與金額、複製／開啟收款入口、儲存和撤銷確認；已結清與封存唯讀狀態 |
| 我的支出 | 依月份切換本人餐費與同月明細 | 點明細回到原餐結果；空名單說明如何記入 |
| 群組 → 跨群組統計 | 各群組消費 | 展開各組的分類橫條、金額與百分比；無群組、無消費狀態 |
| 設定 | 朋友與轉帳、個人名稱、外觀、帳本資料、使用說明、關於帳本 | 預設名稱對話框、明暗模式、教學與已安裝版本 |
| 常用朋友與收款資料 | 搜尋、新增、重新命名、移出常用名單；朋友明細與帳號編輯 | 選單、空搜尋、查看完整帳號對話框、複製、移除帳號／移出名單確認 |
| 常用轉帳 App | Android 搜尋內建銀行、新增、移除與指定預設 | 結果頁可切換或複製，開啟失敗可自行轉帳。iOS 保留「我的轉帳 App」與自訂捷徑 |
| 備份與還原 | 匯出備份檔、從備份檔還原 | Android 系統檔案選擇器、還原預覽確認、取消、操作中、錯誤、完成與未支援平台狀態 |
| 啟動 | 讀取本機帳本 | 讀取中、失敗說明與重試 |

## 本輪修改檔案

| 範圍 | 檔案 |
| --- | --- |
| 全 App 主題與元件 | [app.dart](../lib/app.dart)、[app_theme.dart](../lib/app_theme.dart)、[ui.dart](../lib/ui.dart) |
| 首頁、設定、我的支出 | [home_screen.dart](../lib/screens/home_screen.dart)、[personal_expenses_view.dart](../lib/screens/personal_expenses_view.dart) |
| 快速聚餐、結果與紀錄 | [quick_meal_screen.dart](../lib/screens/quick_meal_screen.dart)、[quick_meal_cash.dart](../lib/screens/quick_meal_cash.dart)、[quick_meal_result_screen.dart](../lib/screens/quick_meal_result_screen.dart) |
| 群組、消費與結算 | [group_screens.dart](../lib/screens/group_screens.dart)、[expense_screens.dart](../lib/screens/expense_screens.dart)、[expense_split_controls.dart](../lib/screens/expense_split_controls.dart)、[settlement_screen.dart](../lib/screens/settlement_screen.dart) |
| 朋友、轉帳選單與檔案備份 | [friends_screen.dart](../lib/screens/friends_screen.dart)、[bank_screen.dart](../lib/screens/bank_screen.dart)、[backup_screen.dart](../lib/screens/backup_screen.dart) |
| 呈現層測試 | [ui_accessibility_test.dart](../test/ui_accessibility_test.dart)、[expense_split_form_test.dart](../test/expense_split_form_test.dart)、[file_backup_workflow_test.dart](../test/file_backup_workflow_test.dart)、[personal_expense_result_test.dart](../test/personal_expense_result_test.dart)、[quick_meal_result_ui_test.dart](../test/quick_meal_result_ui_test.dart)、[quick_meal_widget_test.dart](../test/quick_meal_widget_test.dart) |
| 畫面清單 | 本文件 |
