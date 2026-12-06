# SplitTogether 畫面清單

四個底部導覽目的地共用同一個首頁路由。以下列出實際可開啟的頁面與操作層，包含平台提供的選擇器。

| 入口 | 畫面與主要操作 | 子頁、選單與狀態 |
| --- | --- | --- |
| 聚餐 | 開始聚餐分帳、最近三餐、全部聚餐紀錄 | 首次可試範例，完整紀錄可搜尋聚餐名稱、出席姓名或整桌金額，依用餐日分組，搭配日期及本人出席狀態篩選，列出本人餐費或未出席 |
| 快速聚餐 | 帳單、用餐日期、出席者、付款人、找零、分攤預覽與儲存。新餐疑似重複時可查看舊帳或明確新增 | 已選名單、搜尋候選朋友、帶入上次出席者、只加入這餐／新增常用朋友；單人全付、批次新增付款人、移除前核對付款和找零變化、缺項跳轉、多人交付、找零不足或超分、多人付款教學、貼上金額、鍵盤換欄、寫入失敗重試、查看衝突最新版、寫入成功後重新讀取、離開前確認放棄未儲存的修改。空間足夠時在右側即時預覽，窄螢幕、低高度、開鍵盤或大字時改回單欄 |
| 聚餐結果與紀錄 | 本人應付／應收對象、分享或開啟轉帳 App、記入／從我的支出移除 | 區分未參與和不用轉帳，展開「為什麼這樣轉？」核對每人收付、逐筆餘額及最後負擔。完整紀錄右滑或結果頁選單可確認刪除單餐及連動餐費。刪除前提醒已分享的清單不會撤回。歷史重開、整桌分享可選擇附上計算說明、預覽個別提醒、標示平分尾差、複製收款帳號。編輯可改日期及選填名稱，依人員 ID 比對差異，展開新清單後可確認更新。系統分享由使用者選 App |
| 分帳教學 | 範例輸入、範例結果、略過及開始真實聚餐 | 首頁依已看過範例結果的偏好顯示；設定可重看。示意轉帳按鈕停用 |
| 群組 | 新增消費、總應付、總應收及淨額、跨群組統計、使用中／已封存清單、建立／編輯群組、群組明細 | 分列個人與全組餘額狀態，全組結清才可封存，已封存仍可解除；明細有群組消費分類篩選、分類統計、成員及轉帳建議入口 |
| 群組成員 | 成員管理、新增成員、連結常用朋友 | 成員選單可改名、連結或停用；底部選單支援輸入姓名、搜尋朋友及選填收款資料；停用前確認 |
| 消費 | 新增／編輯表單、明細 | 平分與個人加點、新增時可清空或全選分攤者、份數、百分比、指定金額與補足差額。重設勾選成員份數、份數與百分比精確輸入對話框；平分可展開變更方式，更多資料摘要列出日期、分類及有無備註；刪除前核對餘額變化並確認 |
| 建議怎麼轉帳與還款 | 建議與範例說明、成員餘額來源、還款紀錄、登記還款 | 選付款與收款成員、日期與金額、依實付金額複製指定對象的收款資訊、另開自己的銀行、核對群組剩餘應付和更新後的建議、全組清單預覽、儲存和刪除紀錄確認、更正最後登記的還款金額；已結清與封存唯讀狀態 |
| 我的支出 | 點年月跳月、查看當月未記入的餐、依月份切換本人餐費與同月明細 | 點明細回到原餐結果；依空帳本、尚未記帳或月份無資料引導開始、回看或切月 |
| 群組 → 跨群組統計 | 各群組消費 | 展開各組的分類橫條、金額與百分比；無群組、無消費狀態 |
| 設定 | 朋友與轉帳、帳本與教學、個人偏好、關於帳本 | 預設名稱對話框、明暗模式、教學、查看及複製安裝版本與組建。CI Preview 另列 12 碼來源 commit |
| 常用朋友與收款資料 | 搜尋、新增、重新命名、同名確認、移出常用名單；朋友明細與帳號編輯 | 選單、空搜尋、查看完整帳號對話框、複製、移除帳號／移出名單確認 |
| 常用轉帳 App | Android 搜尋內建銀行、新增、移除與指定預設 | 結果頁可切換或複製，開啟失敗可查看轉帳資訊或切換銀行。iOS 保留「我的轉帳 App」與自訂捷徑 |
| 備份與還原 | 匯出備份檔、從備份檔還原 | Android 系統檔案選擇器、未加密與本機儲存提示、還原預覽列出日期、筆數、還原範圍及需重新設定項目、確認、取消、操作中、錯誤、完成與未支援平台狀態 |
| 啟動 | 讀取本機帳本 | 讀取中、失敗說明與重試 |

## 本輪修改檔案

| 範圍 | 檔案 |
| --- | --- |
| 全 App 主題與元件 | [app.dart](../lib/app.dart)、[app_theme.dart](../lib/app_theme.dart)、[ui.dart](../lib/ui.dart) |
| 首頁、設定、我的支出 | [home_screen.dart](../lib/screens/home_screen.dart)、[personal_expenses_view.dart](../lib/screens/personal_expenses_view.dart) |
| 快速聚餐、結果與紀錄 | [quick_meal_screen.dart](../lib/screens/quick_meal_screen.dart)、[quick_meal_cash.dart](../lib/screens/quick_meal_cash.dart)、[quick_meal_result_screen.dart](../lib/screens/quick_meal_result_screen.dart) |
| 群組、消費與結算 | [group_screens.dart](../lib/screens/group_screens.dart)、[expense_screens.dart](../lib/screens/expense_screens.dart)、[expense_split_controls.dart](../lib/screens/expense_split_controls.dart)、[expense_additions.dart](../lib/screens/expense_additions.dart)、[settlement_screen.dart](../lib/screens/settlement_screen.dart) |
| 朋友、轉帳選單與檔案備份 | [friends_screen.dart](../lib/screens/friends_screen.dart)、[bank_screen.dart](../lib/screens/bank_screen.dart)、[backup_screen.dart](../lib/screens/backup_screen.dart) |
| 呈現層測試 | [ui_accessibility_test.dart](../test/ui_accessibility_test.dart)、[expense_split_form_test.dart](../test/expense_split_form_test.dart)、[file_backup_workflow_test.dart](../test/file_backup_workflow_test.dart)、[personal_expense_result_test.dart](../test/personal_expense_result_test.dart)、[quick_meal_result_ui_test.dart](../test/quick_meal_result_ui_test.dart)、[quick_meal_widget_test.dart](../test/quick_meal_widget_test.dart) |
| 畫面清單 | 本文件 |
