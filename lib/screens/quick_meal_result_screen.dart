import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../domain.dart';
import '../meal_calculation.dart';
import '../meal_share.dart';
import '../state.dart';
import '../ui.dart';
import '../warm_ui.dart';
import 'bank_screen.dart' show BankOpenActions, RecipientTransferActions;
import 'meal_image_screen.dart';
import 'meal_progress.dart';
import 'quick_meal_delete.dart';
import 'quick_meal_screen.dart' show QuickMealScreen;

enum _ListAction { copy, share }

bool get _canShareImage =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

Future<void> _copyText(
  BuildContext context,
  String text,
  String success,
) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await Clipboard.setData(ClipboardData(text: text));
    messenger.showSnackBar(SnackBar(content: Text(success)));
  } catch (_) {
    messenger.showSnackBar(const SnackBar(content: Text('無法使用剪貼簿，請再試一次。')));
  }
}

Future<void> _previewText(
  BuildContext context,
  String brief, {
  String? recipient,
  String? detailedText,
  QuickMeal? meal,
}) async {
  final wholeTable = recipient == null;
  var includeDetails = false;
  final selection = await showDialog<(_ListAction, String)>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) {
        final text = includeDetails ? detailedText! : brief;
        return AlertDialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 24,
          ),
          title: Text(wholeTable ? '預覽分帳清單' : '預覽個別提醒'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (detailedText != null)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('附上計算說明'),
                  value: includeDetails,
                  onChanged: (value) {
                    WarmMotion.select();
                    update(() => includeDetails = value);
                  },
                ),
              AnimatedSize(
                duration: WarmMotion.reduced(ctx)
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                alignment: Alignment.topLeft,
                child: Align(alignment: Alignment.topLeft, child: Text(text)),
              ),
              if (wholeTable && meal != null && _canShareImage) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () =>
                      openPage<void>(ctx, MealImageScreen(meal: meal)),
                  icon: const Icon(Icons.image_outlined),
                  label: const Text('預覽分帳圖片'),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            if (wholeTable)
              TextButton(
                onPressed: () => Navigator.pop(ctx, (_ListAction.copy, text)),
                child: const Text('複製清單'),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, (
                wholeTable ? _ListAction.share : _ListAction.copy,
                text,
              )),
              child: Text(wholeTable ? '開啟系統分享' : '確認複製'),
            ),
          ],
        );
      },
    ),
  );
  if (!context.mounted || selection == null) return;
  final (action, text) = selection;
  if (action == _ListAction.copy) {
    await _copyText(
      context,
      text,
      wholeTable ? '已複製分帳清單' : '已複製給$recipient的提醒',
    );
    return;
  }
  final messenger = ScaffoldMessenger.of(context);
  try {
    await shareMealText(text);
  } catch (_) {
    messenger.showSnackBar(const SnackBar(content: Text('無法開啟系統分享，可先複製清單。')));
  }
}

class QuickMealResultScreen extends StatelessWidget {
  const QuickMealResultScreen({
    super.key,
    required this.meal,
    this.justSaved = false,
  });

  final QuickMeal meal;
  final bool justSaved;

  void _previewTable(BuildContext context, QuickMeal current) {
    _previewText(
      context,
      current.shareText,
      detailedText: current.detailedShareText,
      meal: current,
    );
  }

  Future<void> _edit(BuildContext context, QuickMeal original) async {
    final updated = await openPage<QuickMeal>(
      context,
      QuickMealScreen(originalMeal: original),
    );
    if (updated != null &&
        context.mounted &&
        (!original.hasSameSettlement(updated) ||
            original.mealDate != updated.mealDate)) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: const Text('如果已分享舊清單，請重新分享'),
            action: SnackBarAction(
              label: '預覽新版',
              onPressed: () {
                if (!context.mounted ||
                    ModalRoute.of(context)?.isCurrent != true) {
                  return;
                }
                final latest = AppScope.of(context).data.quickMeals
                    .where((m) => m.id == updated.id)
                    .firstOrNull;
                if (latest != null) _previewTable(context, latest);
              },
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context).data;
    final savedMeal = data.quickMeals
        .where((saved) => saved.id == meal.id)
        .firstOrNull;
    final current = savedMeal ?? meal;
    void previewTable() => _previewTable(context, current);

    final progress = savedMeal == null ? null : data.progressFor(current);
    final owes = current.transfers.any(
      (t) => t.fromId == quickMealSelfId && !(progress?.marked(t) ?? false),
    );
    final shareFirst =
        !owes && current.transfers.any((t) => t.toId == quickMealSelfId);
    final compact =
        MediaQuery.sizeOf(context).width <
        16 * MediaQuery.textScalerOf(context).scale(20);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          '聚餐分帳結果',
          style: compact ? Theme.of(context).textTheme.titleMedium : null,
        ),
        titleSpacing: compact ? 4 : null,
        actions: [
          if (savedMeal != null && compact)
            IconButton(
              tooltip: '編輯這餐',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => _edit(context, savedMeal),
            )
          else if (savedMeal != null)
            TextButton.icon(
              onPressed: () => _edit(context, savedMeal),
              label: const Text('編輯這餐'),
              icon: const Icon(Icons.edit_outlined, size: 18),
              iconAlignment: IconAlignment.end,
            ),
          if (savedMeal != null)
            PopupMenuButton<String>(
              tooltip: '更多操作',
              icon: const Icon(Icons.more_horiz),
              onSelected: (_) async {
                final deleted = await confirmMealDeletion(context, savedMeal);
                if (deleted && context.mounted) Navigator.pop(context);
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'delete',
                  child: Text(
                    '刪除這餐',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
      body: PageBody(
        children: [
          _PersonalSummary(
            meal: current,
            saved: savedMeal != null,
            progress: progress,
            justSaved: justSaved,
            onShare: shareFirst ? previewTable : null,
          ),
          const SizedBox(height: 12),
          if (savedMeal != null && savedMeal.selfShare > 0)
            _PersonalExpenseAction(
              key: ValueKey(savedMeal.id),
              meal: savedMeal,
            ),
          if (owes) ...[
            BankOpenActions(
              primary: true,
              transferInfo: _TransferInfo(meal: current, progress: progress),
            ),
            const SizedBox(height: 6),
            const Text('請到轉帳 App 確認付款。開啟 App 不會登記還款。'),
          ],
          if (!shareFirst)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: OutlinedButton.icon(
                key: const ValueKey('meal-share-list'),
                onPressed: previewTable,
                icon: const Icon(Icons.share_outlined),
                label: const Text('分享分帳清單'),
              ),
            ),
          const Divider(),
          MealBreakdown(
            meal: current,
            progress: progress,
            onCopy: () => _copyText(context, current.shareText, '已複製簡版清單'),
          ),
        ],
      ),
    );
  }
}

class _SuccessCheck extends StatelessWidget {
  const _SuccessCheck({required this.animate, this.circled = false});
  final bool animate, circled;

  @override
  Widget build(BuildContext context) {
    final icon = Icon(
      circled ? Icons.check_circle_outline : Icons.check_rounded,
      size: 20,
      color: Theme.of(context).colorScheme.primary,
    );
    if (!animate || WarmMotion.reduced(context)) return icon;
    // 返回已捲出視窗的摘要列時，不重播進場動效。
    final entering =
        !circled || ModalRoute.of(context)?.animation?.isCompleted != true;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: entering ? 0 : 1, end: 1),
      duration: Duration(milliseconds: circled ? 300 : 220),
      curve: Curves.easeOutBack,
      builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
      child: icon,
    );
  }
}

class _PersonalExpenseAction extends StatefulWidget {
  const _PersonalExpenseAction({super.key, required this.meal});
  final QuickMeal meal;

  @override
  State<_PersonalExpenseAction> createState() => _PersonalExpenseActionState();
}

class _PersonalExpenseActionState extends State<_PersonalExpenseAction> {
  bool _busy = false;
  bool _justRecorded = false;
  String? _error;

  Future<void> _record(bool recorded) async {
    if (_busy) return;
    final controller = AppScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      await controller.change(
        (repo) => repo.setQuickMealPersonalExpense(widget.meal.id, recorded),
      );
      if (!mounted) return;
      _justRecorded = recorded;
      if (recorded) WarmMotion.success();
      if (!recorded) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(content: Text('已從我的支出移除，聚餐紀錄仍保留。')));
      }
    } catch (_) {
      error = recorded ? '無法記入我的支出，請再試一次。' : '無法從我的支出移除，請再試一次。';
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 6,
        runSpacing: 4,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.receipt_long_outlined,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: LedgerAmount(
                  '你的餐費 ${Money.format(widget.meal.selfShare)}',
                ),
              ),
            ],
          ),
          if (widget.meal.recordedAsPersonalExpense)
            Semantics(
              liveRegion: true,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  borderRadius: LedgerStyle.radius,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _SuccessCheck(animate: _justRecorded),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          '已記入我的支出',
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _record(true),
              icon: const Icon(Icons.receipt_long_outlined),
              label: const Text('記入我的支出'),
            ),
        ],
      ),
      if (widget.meal.recordedAsPersonalExpense)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: _busy ? null : () => _record(false),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 30),
              foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            child: const Text(
              '從我的支出移除',
              style: TextStyle(decoration: TextDecoration.underline),
            ),
          ),
        ),
      if (_error != null)
        Semantics(
          liveRegion: true,
          child: Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
    ],
  );
}

class _TransferInfo extends StatelessWidget {
  const _TransferInfo({
    required this.meal,
    this.nameInHeading = false,
    this.progress,
  });
  final MealProgress? progress;
  final QuickMeal meal;
  final bool nameInHeading;

  @override
  Widget build(BuildContext context) {
    final outgoing = meal.transfers
        .where(
          (t) => t.fromId == quickMealSelfId && !(progress?.marked(t) ?? false),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final transfer in outgoing) ...[
          if (!nameInHeading) ...[
            const SizedBox(height: 12),
            LedgerAmount(
              '轉給${meal.people[transfer.toId]} ${Money.format(transfer.amount)}',
            ),
          ],
          RecipientTransferActions(
            key: ValueKey((transfer.toId, transfer.amount)),
            friendId: transfer.toId,
            name: meal.people[transfer.toId]!,
            amount: transfer.amount,
            accountKey: ValueKey(
              outgoing.length > 1
                  ? 'meal-bank-copy-${transfer.toId}'
                  : 'meal-bank-copy-account',
            ),
          ),
        ],
      ],
    );
  }
}

class _PersonalSummary extends StatelessWidget {
  const _PersonalSummary({
    required this.meal,
    this.onShare,
    this.example = false,
    this.saved = false,
    this.progress,
    this.justSaved = false,
  });
  final QuickMeal meal;
  final VoidCallback? onShare;
  final bool example, saved, justSaved;
  final MealProgress? progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final transfers = meal.transfers;
    final outgoing = transfers
        .where((t) => t.fromId == quickMealSelfId)
        .toList();
    final incoming = transfers.where((t) => t.toId == quickMealSelfId).toList();
    final outgoingTotal = outgoing.fold<int>(0, (sum, t) => sum + t.amount);
    final incomingTotal = incoming.fold<int>(0, (sum, t) => sum + t.amount);
    final pending = outgoing
        .where((t) => !(progress?.marked(t) ?? false))
        .toList();
    final remaining = pending.fold<int>(0, (sum, t) => sum + t.amount);
    final received = progress?.amounts(incoming: true).done ?? 0;
    final recipient = pending.length == 1
        ? meal.people[pending.single.toId]
        : null;
    // 長姓名置於金額下方，放大字體時也能先看到要付多少。
    final nameInHeading =
        recipient != null &&
        recipient.characters.length <= 12 &&
        !(MediaQuery.sizeOf(context).width < 400 &&
            MediaQuery.textScalerOf(context).scale(20) > 28);
    final foreground = theme.colorScheme.onSurface;
    // 長標題與大字另放在金額後方，避免首屏的應收應付被擠下去。
    final titleAbove =
        meal.title.isNotEmpty &&
        meal.title.characters.length <= 8 &&
        !meal.title.contains('\n') &&
        MediaQuery.textScalerOf(context).scale(16) <= 19;
    final titleStyle = theme.textTheme.titleMedium?.copyWith(color: foreground);
    Widget heading(String label, {int? amount, required bool first}) {
      final money = amount == null ? '' : Money.format(amount);
      final illustrate =
          first &&
          MediaQuery.textScalerOf(context).scale(16) <= 19 &&
          MediaQuery.sizeOf(context).width >= 352 &&
          money.length <= 8 &&
          label.characters.length <= 8;
      final title = Semantics(
        container: true,
        header: true,
        key: first ? const ValueKey('meal-personal-summary') : null,
        child: amount == null
            ? LedgerAmount(label, prominent: true, color: foreground)
            : Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '$label ',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                        color: foreground,
                      ),
                    ),
                    TextSpan(text: money),
                  ],
                ),
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  fontSize: illustrate ? (money.length <= 6 ? 46 : 36) : 28,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  height: 1.18,
                  color: foreground,
                ),
              ),
      );
      if (!illustrate) return title;
      return Row(
        children: [
          Expanded(child: title),
          const SizedBox(width: 8),
          TableArt(
            amount == null ? TablePicture.hotpot : TablePicture.purse,
            width: 128,
            height: 106,
          ),
        ],
      );
    }

    return WarmPanel(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (saved) ...[
            Wrap(
              alignment: titleAbove
                  ? WrapAlignment.spaceBetween
                  : WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                if (titleAbove) Text(meal.title, style: titleStyle),
                Wrap(
                  spacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(_mealDate(meal), style: theme.textTheme.bodyMedium),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _SuccessCheck(animate: justSaved, circled: true),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text('已儲存', style: theme.textTheme.labelLarge),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 6),
          ],
          if (outgoing.isNotEmpty) ...[
            heading(
              pending.isEmpty
                  ? '這餐你已付款'
                  : nameInHeading
                  ? '你要轉給$recipient'
                  : '你要轉出',
              amount: pending.isEmpty ? outgoingTotal : remaining,
              first: true,
            ),
          ],
          if (incoming.isNotEmpty) ...[
            if (outgoing.isNotEmpty) const SizedBox(height: 12),
            heading(
              received == incomingTotal
                  ? '這餐你已收齊'
                  : received > 0
                  ? '這餐你還應收'
                  : '這餐你應收',
              amount: received == incomingTotal
                  ? incomingTotal
                  : incomingTotal - received,
              first: outgoing.isEmpty,
            ),
            for (final transfer in incoming) ...[
              if (progress?.marked(transfer) ?? false)
                LedgerAmount.detail(
                  '已收到${meal.people[transfer.fromId]}的 ${Money.format(transfer.amount)}',
                )
              else ...[
                LedgerAmount(
                  '${meal.people[transfer.fromId]} 要轉給你 ${Money.format(transfer.amount)}',
                  color: foreground,
                ),
                if (!example)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: ValueKey('meal-copy-for-${transfer.fromId}'),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                      ),
                      onPressed: () => _previewText(
                        context,
                        '${_mealDate(meal)}\n${meal.people[transfer.fromId]}，請轉給我 ${Money.format(transfer.amount)}',
                        recipient: meal.people[transfer.fromId]!,
                      ),
                      icon: const Icon(Icons.copy_outlined),
                      label: Text('複製給${meal.people[transfer.fromId]}'),
                    ),
                  ),
              ],
            ],
          ],
          if (!meal.people.containsKey(quickMealSelfId))
            heading('你未參與這餐', first: true)
          else if (outgoing.isEmpty && incoming.isEmpty) ...[
            heading('這餐你不用轉帳', first: true),
            Text('應轉金額 ${Money.format(0)}'),
          ],
          if (!example && pending.isNotEmpty)
            _TransferInfo(
              meal: meal,
              nameInHeading: nameInHeading,
              progress: progress,
            ),
          if (progress?.review.isNotEmpty ?? false)
            const Text('有舊收付款標記需核對，請先查看下方清單再轉帳。'),
          if (saved && meal.title.isNotEmpty && !titleAbove)
            Text(meal.title, style: titleStyle),
          const SizedBox(height: 6),
          LedgerAmount.detail(
            '本餐 ${Money.format(meal.total)} · ${meal.people.length} 人平分 · ${meal.payerNames} 先付',
            color: foreground,
          ),
          if (example && outgoing.isNotEmpty) ...[
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: null,
              icon: const Icon(Icons.open_in_new),
              label: const Text('選擇我的轉帳 App'),
            ),
            const SizedBox(height: 6),
            const Text('這是示意按鈕。自己分帳時，可從這裡選擇轉帳 App。'),
          ] else if (onShare != null) ...[
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const ValueKey('meal-share-list'),
              onPressed: onShare,
              icon: const Icon(Icons.share_outlined),
              label: const Text('分享分帳清單'),
            ),
          ],
        ],
      ),
    );
  }
}

class MealBreakdown extends StatelessWidget {
  const MealBreakdown({
    super.key,
    required this.meal,
    this.insidePreview = false,
    this.progress,
    this.onCopy,
  });

  final QuickMeal meal;
  final bool insidePreview;
  final MealProgress? progress;
  final VoidCallback? onCopy;

  @override
  Widget build(BuildContext context) {
    final transfers = meal.transfers;
    final showCashDetails =
        !insidePreview ||
        meal.payments.length > 1 ||
        meal.changeReceived.isNotEmpty;
    // 依這筆聚餐實際保存的份額標示，舊餐的尾差歸屬不一定符合目前排序。
    final baseShare = meal.shares.values.reduce((a, b) => a < b ? a : b);
    final shares = [
      for (final person in meal.people.entries)
        _AmountLine(
          key: ValueKey('meal-share-${person.key}'),
          label: insidePreview
              ? person.value
              : _participantName(meal, person.key),
          equation: insidePreview ? null : _balanceEquation(meal, person.key),
          amountLabel: insidePreview ? null : '應分攤',
          amount: meal.shares[person.key]!,
          detail: [
            if (meal.shares[person.key]! > baseShare)
              '含 ${Money.format(meal.shares[person.key]! - baseShare)} 平分尾差',
            if (showCashDetails) meal.paymentExplanation(person.key),
          ].join('\n'),
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (insidePreview) ...[const SectionTitle('每人分攤'), ...shares],
        if (onCopy == null)
          const SectionTitle('全桌應轉清單')
        else
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Semantics(
                header: true,
                child: Text(
                  '全桌應轉清單',
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              if (progress != null && _canShareImage)
                TextButton.icon(
                  onPressed: () =>
                      openPage<void>(context, MealImageScreen(meal: meal)),
                  icon: const Icon(Icons.image_outlined, size: 18),
                  label: const Text('分帳圖片'),
                ),
              TextButton.icon(
                onPressed: onCopy,
                icon: const Icon(Icons.copy, size: 18),
                label: const Text('複製簡版清單'),
              ),
            ],
          ),
        if (progress != null) MealProgressSummary(progress: progress!),
        if (transfers.isEmpty)
          const Text('這一餐沒有需要轉帳的款項。')
        else
          for (final transfer in transfers) ...[
            _TransferLine(
              key: ValueKey((transfer.fromId, transfer.toId)),
              transfer: transfer,
              people: meal.people,
              showAvatars: !insidePreview,
              useCustomAvatars: progress != null,
            ),
            if (progress != null)
              MealMarkButton(
                key: ValueKey(mealMark(meal, transfer)),
                meal: meal,
                mark: mealMark(meal, transfer),
                marked: progress!.marked(transfer),
              ),
          ],
        if (!insidePreview) ...[
          const SizedBox(height: 12),
          const Divider(height: 1),
          ExpansionTile(
            key: const PageStorageKey<String>('meal-share-details'),
            tilePadding: const EdgeInsets.symmetric(horizontal: 6),
            leading: const Icon(Icons.help_outline_rounded),
            onExpansionChanged: (_) => WarmMotion.select(),
            title: const Text('為什麼這樣轉？'),
            subtitle: const Text('實付與找零明細'),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            children: [_MealExplanation(meal, shares)],
          ),
        ],
      ],
    );
  }
}

class _TransferLine extends StatelessWidget {
  const _TransferLine({
    super.key,
    required this.transfer,
    required this.people,
    required this.showAvatars,
    required this.useCustomAvatars,
  });

  final Transfer transfer;
  final Map<String, String> people;
  final bool showAvatars;
  final bool useCustomAvatars;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final from = people[transfer.fromId]!;
    final to = people[transfer.toId]!;
    final mine =
        transfer.fromId == quickMealSelfId || transfer.toId == quickMealSelfId;
    final nameStyle = theme.textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.w700,
    );
    // 大字或長姓名優先讓完整文字換行，避免頭像擠壓姓名與金額。
    final illustrated =
        showAvatars &&
        MediaQuery.sizeOf(context).width >= 352 &&
        MediaQuery.textScalerOf(context).scale(16) <= 20 &&
        from.characters.length + to.characters.length <= 8;
    final amount = Money.format(transfer.amount);
    return Semantics(
      label: '$from轉給$to，$amount',
      excludeSemantics: true,
      child: Container(
        decoration: BoxDecoration(
          color: mine ? theme.colorScheme.primaryContainer : null,
          borderRadius: mine ? LedgerStyle.radius : null,
          border: mine
              ? null
              : Border(
                  bottom: BorderSide(color: theme.colorScheme.outlineVariant),
                ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 10,
          runSpacing: 4,
          children: [
            if (illustrated)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TableAvatar(
                    id: transfer.fromId,
                    size: 50,
                    useCustomAvatars: useCustomAvatars,
                  ),
                  const SizedBox(width: 6),
                  Flexible(child: Text(from, style: nameStyle)),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8),
                    child: Icon(Icons.arrow_forward_rounded, size: 20),
                  ),
                  TableAvatar(
                    id: transfer.toId,
                    size: 50,
                    useCustomAvatars: useCustomAvatars,
                  ),
                  const SizedBox(width: 6),
                  Flexible(child: Text(to, style: nameStyle)),
                ],
              )
            else
              Text('$from → $to', style: nameStyle),
            LedgerAmount(amount),
          ],
        ),
      ),
    );
  }
}

// 依目前這一餐推導，編輯後不沿用上一次的說明。
class _MealExplanation extends StatelessWidget {
  const _MealExplanation(this.meal, this.rows);

  final QuickMeal meal;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final calculation = MealCalculation(meal);
    final count = meal.people.length;
    final byShare = <int, List<String>>{};
    final names = <String, String>{};
    for (final id in meal.people.keys) {
      final name = _participantName(meal, id);
      names[id] = name;
      (byShare[meal.shares[id]!] ??= []).add(name);
    }
    final exact = byShare.length == 1;
    final steps = calculation.steps;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle('1　這餐怎麼分？'),
          LedgerAmount(
            '${Money.format(meal.total)} ÷ $count 人'
            '${exact ? ' ＝ 每人 ${Money.format(byShare.keys.single)}' : ''}',
          ),
          if (!exact) const Text('平分到小數第二位仍有尾差，部分人會多分攤 NT\$0.01。以下沿用這餐儲存的份額。'),
          for (final group in byShare.entries)
            LedgerAmount.detail(
              '${group.value.join('、')}　${group.value.length > 1 ? '各 ' : ''}${Money.format(group.key)}',
            ),
          const SectionTitle('2　誰多付、誰少付？'),
          const Text('交給店家的錢扣掉拿到的找零，就是實際墊付。多付的要收回，少付的要補上。'),
          ...rows,
          if (steps.isNotEmpty) ...[
            const SectionTitle('3　為什麼轉給這個人？'),
            const Text('每次先配對剩餘應付最多和應收最多的人。以兩人中較小的金額為準，剩下的再接著算。'),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('以下為轉帳計算示意，不代表已完成實際付款。實際轉帳順序不必與示意順序相同。'),
            ),
            for (final (index, step) in steps.indexed)
              _TransferStep(index + 1, step, names),
          ],
          if (steps.isNotEmpty &&
              calculation.people.values.every((p) => p.remaining == 0))
            const Text('照建議轉完後，每個人的應收、應付都會歸零。'),
          const SectionTitle('最後驗算'),
          Text(
            steps.isEmpty
                ? '所有人都已付足自己的餐費，不需要轉帳。'
                : '假設照清單轉完，實際墊付加上轉出的錢，再扣掉收到的錢，就是最後負擔。',
          ),
          for (final entry in calculation.people.entries)
            _burden(names[entry.key]!, entry.key, entry.value),
        ],
      ),
    );
  }

  Widget _burden(String name, String id, MealPersonCalculation person) {
    final net = meal.netPaidBy(id);
    final terms = [
      if (net >= 0) Money.format(net),
      for (final (index, amount) in person.sent.indexed)
        '${net < 0 && index == 0 ? '' : '＋ '}${Money.format(amount)}',
      if (net < 0)
        '− ${Money.format(-net)}（${(meal.payments[id] ?? 0) == 0 ? '先拿到的找零' : '找零超過交付的部分'}）',
      for (final amount in person.received) '− ${Money.format(amount)}',
    ];
    final matches = person.remaining == 0 && person.burden == meal.shares[id];
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(matches ? '$name　與分攤相符' : '$name　請核對分攤與轉帳金額'),
          LedgerAmount.detail(
            terms.length == 1
                ? '最後負擔 ${Money.format(person.burden)}'
                : '${terms.join(' ')} ＝ ${Money.format(person.burden)}',
          ),
        ],
      ),
    );
  }
}

String _participantName(QuickMeal meal, String id) =>
    id == quickMealSelfId ? '${meal.people[id]}（你）' : meal.people[id]!;

String _balanceEquation(QuickMeal meal, String id) {
  final paid = meal.payments[id] ?? 0;
  final change = meal.changeReceived[id] ?? 0;
  final net = meal.netPaidBy(id);
  final share = meal.shares[id]!;
  final balance = meal.balances[id]!;
  final money = Money.format;
  final lines = <String>[
    if (net < 0 && paid > 0)
      '拿到的找零比交付多　${money(change)} − ${money(paid)} ＝ ${money(-net)}'
    else if (net < 0)
      '沒有先付，先拿到找零 ${money(change)}。'
    else if (change > 0)
      '實際墊付　${money(paid)} − ${money(change)} ＝ ${money(net)}',
    if (balance > 0)
      '多付要收回　${money(net)} − ${money(share)} ＝ ${money(balance)}'
    else if (balance < 0)
      '少付要補上　${money(share)} ${net < 0 ? '＋' : '−'} ${money(net.abs())} ＝ ${money(-balance)}'
    else
      '${money(net)} ＝ ${money(share)}，已付足自己的餐費，不需要轉帳。',
  ];
  return lines.join('\n');
}

class _TransferStep extends StatelessWidget {
  const _TransferStep(this.number, this.step, this.names);
  final int number;
  final MealTransferStep step;
  final Map<String, String> names;

  @override
  Widget build(BuildContext context) {
    final from = names[step.transfer.fromId]!;
    final to = names[step.transfer.toId]!;
    final money = Money.format;
    return Card.outlined(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '第 $number 筆　$from → $to',
              style: Theme.of(context).textTheme.titleMedium,
              semanticsLabel: '第 $number 筆，$from 轉給 $to',
            ),
            const SizedBox(height: 6),
            LedgerAmount.detail(
              '轉帳前，$from 要付 ${money(step.dueBefore)}，$to 要收 ${money(step.receivableBefore)}。',
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: LedgerAmount('建議轉 ${money(step.transfer.amount)}'),
            ),
            Text(
              step.dueAfter == 0 && step.receivableAfter == 0
                  ? '兩邊金額剛好相同，這一筆就能讓雙方結清。'
                  : step.dueAfter == 0
                  ? '這是 $from 剩下的全部應付金額。'
                  : '這是 $to 剩下的全部應收金額。',
            ),
            const SizedBox(height: 6),
            const Text('假設轉完這筆'),
            LedgerAmount.detail(
              '$from還要付 ${money(step.dueAfter)}，$to還要收 ${money(step.receivableAfter)}。',
            ),
          ],
        ),
      ),
    );
  }
}

class _AmountLine extends StatelessWidget {
  const _AmountLine({
    super.key,
    required this.label,
    required this.amount,
    this.detail,
    this.amountLabel,
    this.equation,
  });
  final String label;
  final int amount;
  final String? detail, amountLabel, equation;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 14,
              runSpacing: 2,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(label),
                if (amountLabel == null)
                  LedgerAmount(Money.format(amount))
                else
                  Wrap(
                    spacing: 6,
                    children: [
                      Text(amountLabel!),
                      LedgerAmount(Money.format(amount)),
                    ],
                  ),
              ],
            ),
            if (equation != null) LedgerAmount.detail(equation!),
            if (detail != null && detail!.isNotEmpty)
              LedgerAmount.detail(
                detail!,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
          ],
        ),
      ),
    ),
  );
}

String _mealDate(QuickMeal meal) => shortDate(meal.mealDate);

enum _MealAttendance {
  all('全部'),
  present('我有參與'),
  absent('我未參與');

  const _MealAttendance(this.label);
  final String label;
}

enum _MealPeriod {
  all('全部日期'),
  week('最近 7 天'),
  month('本月'),
  previousMonth('上個月');

  const _MealPeriod(this.label);
  final String label;
}

class QuickMealHistoryScreen extends StatefulWidget {
  const QuickMealHistoryScreen({super.key, this.today});
  final DateTime? today;
  @override
  State<QuickMealHistoryScreen> createState() => _QuickMealHistoryScreenState();
}

class _QuickMealHistoryScreenState extends State<QuickMealHistoryScreen> {
  final _search = TextEditingController();
  _MealPeriod _period = _MealPeriod.all;
  _MealAttendance _attendance = _MealAttendance.all;
  bool _unfinishedOnly = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _clear() {
    setState(() {
      _search.clear();
      _period = _MealPeriod.all;
      _attendance = _MealAttendance.all;
      _unfinishedOnly = false;
    });
  }

  List<QuickMeal> _matchingPeopleAndText(List<QuickMeal> meals) {
    final query = _search.text.trim().toLowerCase();
    int? amount;
    if (query.isNotEmpty) {
      try {
        amount = Money.parseTwd(_search.text);
      } on FormatException {
        /* A name need not be a valid amount. */
      }
    }

    return meals.where((meal) {
      final present = meal.people.containsKey(quickMealSelfId);
      if ((_attendance == _MealAttendance.present && !present) ||
          (_attendance == _MealAttendance.absent && present)) {
        return false;
      }

      return query.isEmpty ||
          meal.total == amount ||
          meal.title.toLowerCase().contains(query) ||
          meal.people.values.any((name) => name.toLowerCase().contains(query));
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context).data;
    final meals = data.quickMeals;
    final candidates = _matchingPeopleAndText(meals)
        .where((m) => !_unfinishedOnly || data.progressFor(m).unfinished)
        .toList();
    final now = (widget.today ?? DateTime.now()).toLocal();
    final start = DateTime(now.year, now.month);
    final range = switch (_period) {
      _MealPeriod.all => null,
      _MealPeriod.week => (
        DateTime(now.year, now.month, now.day - 6),
        DateTime(now.year, now.month, now.day + 1),
      ),
      _MealPeriod.month => (start, DateTime(now.year, now.month + 1)),
      _MealPeriod.previousMonth => (DateTime(now.year, now.month - 1), start),
    };
    final matches = range == null
        ? candidates
        : candidates
              .where(
                (meal) =>
                    !meal.mealDate.isBefore(range.$1) &&
                    meal.mealDate.isBefore(range.$2),
              )
              .toList();
    final canWidenDate =
        _search.text.trim().isNotEmpty &&
        candidates.isNotEmpty &&
        matches.isEmpty;
    // mealDate 已是本地用餐日的午夜，保留原清單的日期與餐次順序。
    final byDay = <DateTime, List<QuickMeal>>{};
    for (final meal in matches) {
      (byDay[meal.mealDate] ??= []).add(meal);
    }
    final filtering =
        _search.text.isNotEmpty ||
        _period != _MealPeriod.all ||
        _attendance != _MealAttendance.all ||
        _unfinishedOnly;
    return Scaffold(
      appBar: AppBar(title: const Text('聚餐紀錄')),
      body: PageBody(
        key: const PageStorageKey('meal-history'),
        children: [
          TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              labelText: '搜尋名稱、朋友或金額',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: '清除搜尋',
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(_search.clear),
                    ),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Icon(
                Icons.date_range_outlined,
                semanticLabel: '日期',
                size: 20,
              ),
              for (final period in _MealPeriod.values)
                ChoiceChip(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 6,
                  ),
                  labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                  label: Text(period.label),
                  selected: period == _period,
                  onSelected: (_) {
                    if (_period == period) return;
                    WarmMotion.select();
                    setState(() => _period = period);
                  },
                ),
            ],
          ),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Icon(Icons.people_outline, semanticLabel: '出席', size: 20),
              for (final attendance in _MealAttendance.values)
                ChoiceChip(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 6,
                  ),
                  labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                  label: Text(attendance.label),
                  selected: attendance == _attendance,
                  onSelected: (_) {
                    if (_attendance == attendance) return;
                    WarmMotion.select();
                    setState(() => _attendance = attendance);
                  },
                ),
              FilterChip(
                label: const Text('尚未結清'),
                selected: _unfinishedOnly,
                onSelected: (value) {
                  WarmMotion.select();
                  setState(() => _unfinishedOnly = value);
                },
              ),
            ],
          ),
          if (filtering && matches.isNotEmpty)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: _clear, child: const Text('清除篩選')),
            ),
          const SizedBox(height: 8),
          if (meals.isEmpty)
            EmptyCard(
              Icons.restaurant_outlined,
              '尚無聚餐紀錄',
              '儲存第一餐後，即可在這裡回看分攤與應轉清單。',
              action: FilledButton(
                onPressed: () =>
                    openPage<void>(context, const QuickMealScreen()),
                child: const Text('開始聚餐分帳'),
              ),
            )
          else if (matches.isEmpty)
            EmptyCard(
              Icons.search_off,
              '找不到符合的聚餐',
              canWidenDate
                  ? '其他日期有符合的聚餐，可保留搜尋文字和出席條件。'
                  : _unfinishedOnly
                  ? '這些條件下沒有待確認的款項。'
                  : '試試其他名稱、朋友或金額，也可以調整日期和出席條件。',
              action: Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (canWidenDate)
                    FilledButton(
                      onPressed: () =>
                          setState(() => _period = _MealPeriod.all),
                      child: const Text('改搜全部日期'),
                    ),
                  OutlinedButton(onPressed: _clear, child: const Text('清除篩選')),
                ],
              ),
            ),
          for (final day in byDay.entries) ...[
            SectionTitle(shortDate(day.key), key: ValueKey(day.key)),
            for (final meal in day.value)
              MealDeleteReveal(
                key: ValueKey(meal.id),
                meal: meal,
                child: QuickMealHistoryTile(meal: meal, showDate: false),
              ),
          ],
        ],
      ),
    );
  }
}

class QuickMealHistoryTile extends StatelessWidget {
  const QuickMealHistoryTile({
    super.key,
    required this.meal,
    this.showDate = true,
  });
  final bool showDate;
  final QuickMeal meal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final large =
        MediaQuery.textScalerOf(context).scale(16) > 19 ||
        MediaQuery.sizeOf(context).width < 352;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final progress = AppScope.of(context).data.progressFor(meal);
    final info = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          meal.displayTitle,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        Text(
          showDate
              ? '${_mealDate(meal)} · ${meal.people.length} 人'
              : '${meal.people.length} 人平分',
          style: muted,
        ),
      ],
    );
    final cost = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: large
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.end,
      children: [
        LedgerAmount(Money.format(meal.total)),
        LedgerAmount.detail(
          meal.people.containsKey(quickMealSelfId)
              ? '你的餐費 ${Money.format(meal.selfShare)}'
              : '你未出席',
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ],
    );
    return Column(
      children: [
        InkWell(
          key: ValueKey('meal-history-${meal.id}'),
          borderRadius: LedgerStyle.radius,
          onTap: () {
            FocusManager.instance.primaryFocus?.unfocus();
            openPage<void>(context, QuickMealResultScreen(meal: meal));
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                if (!large) ...[
                  TableArt(mealPicture(meal.title), width: 62, height: 62),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (large) ...[
                        info,
                        cost,
                      ] else
                        Row(
                          children: [
                            Expanded(child: info),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: cost,
                              ),
                            ),
                          ],
                        ),
                      const SizedBox(height: 2),
                      Text('${meal.payerNames} 先付 · 已儲存', style: muted),
                      if (progress.review.isNotEmpty)
                        Text('收付款需核對', style: theme.textTheme.labelLarge)
                      else if (meal.transfers.isNotEmpty)
                        Text(
                          progress.unfinished
                              ? '收付款已確認 ${progress.confirmedCount}／${meal.transfers.length} 筆'
                              : '全桌已結清',
                          style: theme.textTheme.labelLarge,
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.chevron_right, size: 18),
              ],
            ),
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }
}

class QuickMealExampleScreen extends StatefulWidget {
  const QuickMealExampleScreen({super.key, this.showResult = false});
  final bool showResult;

  @override
  State<QuickMealExampleScreen> createState() => _QuickMealExampleScreenState();
}

class _QuickMealExampleScreenState extends State<QuickMealExampleScreen> {
  static final _example = QuickMeal(
    id: 'example',
    createdAt: DateTime.utc(2000),
    total: 60000,
    payerId: 'example-lin',
    people: const {quickMealSelfId: '我', 'example-lin': '小林'},
  );

  @override
  void initState() {
    super.initState();
    if (widget.showResult) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _recordViewedResult(),
      );
    }
  }

  Future<void> _recordViewedResult() async {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    final controller = AppScope.of(context);
    if (controller.data.hasSeenExampleResult) return;
    try {
      await controller.change((repo) => repo.markExampleResultSeen());
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('無法儲存教學進度，下次仍會顯示範例。')));
      }
    }
  }

  void _start(BuildContext context) {
    Navigator.of(context).pushReplacement<void, void>(
      MaterialPageRoute(builder: (_) => const QuickMealScreen()),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('用範例試一次')),
    body: PageBody(
      children: [
        if (!widget.showResult) ...[
          WarmPanel(
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '這一餐怎麼分？',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    const TableArt(TablePicture.hotpot, width: 94, height: 74),
                  ],
                ),
                _AmountLine(label: '帳單總額', amount: _example.total),
                const Divider(height: 1),
                const ListTile(title: Text('今天有哪些人'), subtitle: Text('我、小林')),
                const ListTile(title: Text('誰先付'), subtitle: Text('小林')),
              ],
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => Navigator.of(context).pushReplacement<void, void>(
              MaterialPageRoute(
                builder: (_) => const QuickMealExampleScreen(showResult: true),
              ),
            ),
            child: const Text('看範例結果'),
          ),
          TextButton(
            onPressed: () => _start(context),
            child: const Text('略過範例，直接分帳'),
          ),
        ] else ...[
          _PersonalSummary(meal: _example, example: true),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => _start(context),
            child: const Text('開始聚餐分帳'),
          ),
          MealBreakdown(meal: _example),
        ],
      ],
    ),
  );
}
