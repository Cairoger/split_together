import 'package:material_ui/material_ui.dart';

import '../data/ledger_backup.dart';
import '../services/backup_file_picker.dart';
import '../services/ledger_backup_service.dart';
import '../state.dart';
import '../ui.dart';
import '../warm_ui.dart';

class BackupScreen extends StatefulWidget {
  const BackupScreen({
    super.key,
    this.picker = const AndroidBackupFilePicker(),
  });
  final BackupFilePicker picker;

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  String? activity, message;
  LedgerBackupService get service =>
      LedgerBackupService(AppScope.of(context).repo, widget.picker);

  Future<void> _run(String label, Future<String> Function() action) async {
    if (activity != null) return;
    setState(() {
      activity = label;
      message = null;
    });
    try {
      message = await action();
    } on FormatException catch (error) {
      message = error.message;
    } catch (_) {
      message = '操作未完成，請確認檔案位置及裝置儲存空間後再試。';
    } finally {
      if (mounted) setState(() => activity = null);
    }
  }

  Future<String> _export() async =>
      await service.exportFile() ? '已匯出備份檔。' : '已取消匯出。';

  Future<String> _restore() async {
    final controller = AppScope.of(context);
    final preview = await service.pickForRestore();
    if (preview == null || !mounted) return '已取消還原。';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('還原預覽'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_summary(preview)),
            const SectionTitle('會還原'),
            const Text('依檔案內容還原群組、成員、消費、分攤、還款、常用朋友與封存狀態，以及聚餐、付款、找零和已記入的餐費。'),
            if (!preview.data.mealExtras.isEmpty)
              Text(
                '收付款標記 ${preview.data.mealExtras.marks.values.fold<int>(0, (n, rows) => n + rows.length)} 筆、常用聚餐組合 ${preview.data.mealPresets.length} 組、自訂頭像 ${preview.data.avatars.length} 個。',
              ),
            const SectionTitle('需重新設定'),
            const Text('專用收款帳號欄、常用轉帳 App 和裝置外觀不在備份內。換機後請重新設定，本機已有的偏好會保留。'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('確認還原'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return '已取消還原。';
    // Repository 會在同一筆交易內再次檢查本機帳本是否為空。
    await controller.change((repo) => repo.restoreBackup(preview));
    return '還原完成，可回到首頁查看帳本。';
  }

  String _summary(LedgerBackup snapshot) {
    final local = snapshot.createdAt.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    final time =
        '${shortDate(local)} ${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
    final data = snapshot.data;
    final members = data.groups.fold(0, (n, g) => n + g.members.length);
    final expenses = data.groups.fold(0, (n, g) => n + g.expenses.length);
    final repayments = data.groups.fold(0, (n, g) => n + g.repayments.length);
    return '備份時間　$time\n\n'
        '群組　${data.groups.length} 個\n群組成員　$members 位\n'
        '消費　$expenses 筆\n還款　$repayments 筆\n'
        '快速聚餐　${data.quickMeals.length} 餐\n常用朋友（含封存）　${data.friends.length} 位\n\n'
        '確認後，這些資料會寫入本機空帳本。';
  }

  @override
  Widget build(BuildContext context) {
    final enabled = activity == null;
    return PopScope(
      canPop: enabled,
      child: Scaffold(
        appBar: AppBar(title: const Text('備份與還原')),
        body: PageBody(
          children: [
            if (!widget.picker.isSupported)
              const EmptyCard(
                Icons.file_present_outlined,
                '檔案備份目前僅支援 Android',
                '可在 Android 裝置上的設定匯出或還原帳本。',
              )
            else ...[
              const SectionTitle('手動檔案備份'),
              const WarmPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.file_present_outlined),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '備份前請留意',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 10),
                    Text('備份檔是未加密的 JSON，內含姓名、金額及備註，請妥善保存。銀行收款欄位與裝置設定不會匯出。'),
                    SizedBox(height: 8),
                    Text('要留在本機，可選裝置的「下載」資料夾。備份檔用於還原整本帳。請用聚餐結果的「分享分帳清單」傳給朋友。'),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: enabled ? () => _run('匯出中…', _export) : null,
                icon: const Icon(Icons.file_download_outlined),
                label: const Text('匯出備份檔'),
              ),
              const SizedBox(height: 12),
              const SectionTitle('換機還原'),
              const Text('一般版與 Preview 可互相還原相容的備份檔。請在空帳本選檔，再核對備份日期及筆數。'),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: enabled ? () => _run('準備還原…', _restore) : null,
                icon: const Icon(Icons.restore_outlined),
                label: const Text('從備份檔還原'),
              ),
              if (activity != null) ...[
                const LinearProgressIndicator(),
                Semantics(liveRegion: true, child: Text(activity!)),
              ],
              if (message != null)
                Semantics(
                  liveRegion: true,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(message!),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
