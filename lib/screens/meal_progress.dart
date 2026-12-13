import 'package:material_ui/material_ui.dart';

import '../data/repository.dart' show QuickMealConflict;
import '../domain.dart';
import '../state.dart';
import '../ui.dart';
import '../warm_ui.dart';

/// 只讀取使用者的本機標記。這個元件不碰銀行、分攤、分享或個人餐費。
class MealProgressSummary extends StatelessWidget {
  const MealProgressSummary({super.key, required this.progress});
  final MealProgress progress;

  @override
  Widget build(BuildContext context) {
    final count = progress.meal.transfers.length;
    final confirmed = progress.confirmedCount;
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (count > 0) ...[
            for (final incoming in [true, false])
              if (progress.amounts(incoming: incoming)
                  case (done: final done, total: final total) when total > 0)
                LedgerAmount.detail(
                  '${incoming ? '已收到' : '已付出'} ${Money.format(done)}／${Money.format(total)}',
                ),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: confirmed / count,
              minHeight: 6,
              borderRadius: BorderRadius.circular(8),
              semanticsLabel: '全桌收付款進度，已確認 $confirmed 筆，共 $count 筆',
            ),
            const SizedBox(height: 6),
            Text(
              !progress.unfinished
                  ? '全桌已結清 · 共 $count 筆'
                  : '全桌已確認 $confirmed／$count 筆',
            ),
            Text(
              '確認實際收付後再標記。標記只留在本機，分享仍列出原分帳清單。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
          ],
          if (progress.review.isNotEmpty) ...[
            const SectionTitle('需核對的舊標記'),
            const Text('這餐改過，以下款項與目前的建議不同，未列入進度。請先和朋友核對，避免重複付款。'),
            for (final mark in progress.review) ...[
              LedgerAmount.detail(
                '${mark.fromName} → ${mark.toName}　${Money.format(mark.amount)}',
              ),
              MealMarkButton(
                key: ValueKey(mark),
                meal: progress.meal,
                mark: mark,
                marked: true,
                reviewing: true,
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class MealMarkButton extends StatefulWidget {
  const MealMarkButton({
    super.key,
    required this.meal,
    required this.mark,
    required this.marked,
    this.reviewing = false,
  });
  final QuickMeal meal;
  final MealTransferMark mark;
  final bool marked, reviewing;

  @override
  State<MealMarkButton> createState() => _MealMarkButtonState();
}

class _MealMarkButtonState extends State<MealMarkButton> {
  bool busy = false;

  Future<void> _toggle() async {
    if (busy) return;
    final controller = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final mark = widget.mark;
    final confirm = !widget.marked;
    final meal = widget.meal;
    setState(() => busy = true);
    try {
      if (widget.reviewing &&
          !await confirmAction(
            context,
            '移除舊標記？',
            '${mark.fromName} → ${mark.toName}　${Money.format(mark.amount)}\n只移除這筆舊標記，不會撤回實際付款。',
            '移除舊標記',
          )) {
        return;
      }
      if (!mounted) return;
      await controller.change(
        (repo) => repo.setMealTransfer(meal, mark, confirm),
      );
      if (confirm) {
        WarmMotion.success();
      } else {
        WarmMotion.select();
      }
    } on QuickMealConflict {
      await controller.initialize();
      if (mounted) {
        messenger.showSnackBar(
          const SnackBar(content: Text('這餐已更新，請核對最新的轉帳清單。')),
        );
      }
    } catch (_) {
      if (mounted) {
        messenger.showSnackBar(
          const SnackBar(content: Text('無法更新收付款標記，請再試一次。')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.mark;
    final state = m.toId == quickMealSelfId
        ? '已收到'
        : m.fromId == quickMealSelfId
        ? '已轉出'
        : '已結清';
    final action = widget.reviewing
        ? '移除舊標記'
        : widget.marked
        ? '$state · 取消標記'
        : '標記$state';
    return Align(
      alignment: Alignment.centerRight,
      child: Semantics(
        label: '${m.fromName}轉給${m.toName}，${Money.format(m.amount)}',
        child: TextButton.icon(
          onPressed: busy ? null : _toggle,
          icon: Icon(
            widget.reviewing
                ? Icons.remove_circle_outline
                : widget.marked
                ? Icons.check_circle_rounded
                : Icons.radio_button_unchecked_rounded,
            size: 20,
          ),
          label: Text(action),
        ),
      ),
    );
  }
}
