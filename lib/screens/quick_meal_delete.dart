import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:material_ui/material_ui.dart';

import '../data/repository.dart' show QuickMealConflict;
import '../domain.dart';
import '../state.dart';

Future<bool> confirmMealDeletion(BuildContext context, QuickMeal meal) async {
  final controller = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final deleted = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _DeleteMealDialog(controller: controller, meal: meal),
  );
  if (deleted != true) return false;
  if (messenger.mounted) {
    messenger
      ..clearSnackBars()
      ..showSnackBar(const SnackBar(content: Text('已刪除這餐。')));
  }
  return true;
}

class _DeleteMealDialog extends StatefulWidget {
  const _DeleteMealDialog({required this.controller, required this.meal});
  final AppController controller;
  final QuickMeal meal;

  @override
  State<_DeleteMealDialog> createState() => _DeleteMealDialogState();
}

class _DeleteMealDialogState extends State<_DeleteMealDialog> {
  bool busy = false;
  String? error;

  Future<void> _delete() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      // 共用帳本在寫入成功後重新載入。讀取失敗由既有重新讀取頁處理。
      await widget.controller.change(
        (repo) => repo.deleteQuickMeal(widget.meal),
      );
      if (mounted) Navigator.pop(context, true);
    } on QuickMealConflict {
      // 先回到最新畫面，讓使用者重新核對餐費連動，不能用舊確認直接重試。
      await widget.controller.initialize();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('這餐已有更新，尚未刪除。請重新核對後再刪除。')));
      Navigator.pop(context, false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        error = e is FormatException
            ? '刪除失敗。${e.message}'
            : '刪除失敗，原紀錄已保留。請再試一次。';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final meal = widget.meal;
    final colors = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        scrollable: true,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('刪除這餐？'),
            if (error != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  error!,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: colors.error),
                ),
              ),
          ],
        ),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              meal.displayTitle,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text('用餐日期　${shortDate(meal.mealDate)}'),
            Text('帳單總額　${Money.format(meal.total)}'),
            if (widget.controller.data.mealExtras.marks.containsKey(meal.id))
              const Text('這餐的收付款標記也會移除，實際付款不會撤回。'),
            if (meal.recordedAsPersonalExpense)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '「我的支出」也會移除這筆餐費 ${Money.format(meal.selfShare)}。',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            const SizedBox(height: 8),
            const Text('這只會刪除手機上的紀錄，已分享的分帳清單不會撤回。'),
            const Text('刪除後無法復原。其他聚餐、常用朋友和群組帳目會保留。'),
            const SizedBox(height: 16),
            Text('出席　${meal.people.values.join('、')}'),
            Text('先付　${meal.payerNames}'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.error,
              foregroundColor: colors.onError,
            ),
            onPressed: busy ? null : _delete,
            child: Text(
              busy
                  ? '刪除中…'
                  : error == null
                  ? '確認刪除'
                  : '再試一次',
            ),
          ),
        ],
      ),
    );
  }
}

/// 滑動只控制按鈕的可見範圍。即使滑到底，也必須另外點按並確認。
class MealDeleteReveal extends StatefulWidget {
  const MealDeleteReveal({super.key, required this.meal, required this.child});
  final QuickMeal meal;
  final Widget child;

  @override
  State<MealDeleteReveal> createState() => _MealDeleteRevealState();
}

class _MealDeleteRevealState extends State<MealDeleteReveal>
    with SingleTickerProviderStateMixin {
  late final _slide = AnimationController(vsync: this);
  bool _open = false;

  @override
  void dispose() {
    _slide.dispose();
    super.dispose();
  }

  void _settle(bool open) {
    _open = open;
    final instant =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.reduceMotionOf(context);
    _slide.animateTo(
      open ? 1 : 0,
      duration: instant ? Duration.zero : const Duration(milliseconds: 150),
      curve: Curves.easeOut,
    );
  }

  void _confirm() {
    _settle(false);
    confirmMealDeletion(context, widget.meal);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final width = (MediaQuery.textScalerOf(context).scale(16) * 2 + 32)
        .clamp(88.0, 144.0)
        .toDouble();
    return TapRegion(
      onTapOutside: (_) {
        if (_open) _settle(false);
      },
      child: GestureDetector(
        excludeFromSemantics: true,
        onHorizontalDragStart: (_) => _slide.stop(),
        onHorizontalDragUpdate: (d) => _slide.value += d.delta.dx / width,
        onHorizontalDragEnd: (d) {
          final velocity = d.primaryVelocity ?? 0;
          _settle(velocity.abs() > 300 ? velocity > 0 : _slide.value >= .5);
        },
        onHorizontalDragCancel: () => _settle(_open),
        child: AnimatedBuilder(
          animation: _slide,
          child: widget.child,
          builder: (context, child) {
            final offset = width * _slide.value;
            final exposed = _slide.value == 1;
            return ClipRect(
              child: Stack(
                children: [
                  if (offset > 0)
                    Positioned(
                      left: offset - width,
                      top: 0,
                      bottom: 0,
                      width: width,
                      child: ExcludeSemantics(
                        excluding: !exposed,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: colors.error,
                            foregroundColor: colors.onError,
                            disabledBackgroundColor: colors.error,
                            disabledForegroundColor: colors.onError,
                            shape: const RoundedRectangleBorder(),
                            padding: const EdgeInsets.all(8),
                          ),
                          onPressed: exposed ? _confirm : null,
                          child: const Text('刪除'),
                        ),
                      ),
                    ),
                  Transform.translate(
                    offset: Offset(offset, 0),
                    child: Semantics(
                      customSemanticsActions: exposed
                          ? null
                          : {
                              const CustomSemanticsAction(label: '刪除這餐'):
                                  _confirm,
                            },
                      child: child,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
