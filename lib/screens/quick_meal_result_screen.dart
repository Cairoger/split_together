import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../bank_launcher.dart';
import '../domain.dart';
import '../meal_share.dart';
import '../state.dart';
import '../ui.dart';
import 'bank_screen.dart' show BankOpenActions, CopyTransferButton;
import 'friends_screen.dart' show friendAccountSummary;
import 'quick_meal_screen.dart' show QuickMealScreen;

class QuickMealResultScreen extends StatelessWidget {
  const QuickMealResultScreen({super.key, required this.meal});

  final QuickMeal meal;
  Future<void> _copy(BuildContext context, QuickMeal current) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await Clipboard.setData(ClipboardData(text: current.shareText));
      messenger.showSnackBar(const SnackBar(content: Text('已複製分帳清單')));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('無法使用剪貼簿，請再試一次。')));
    }
  }

  Future<void> _share(BuildContext context, QuickMeal current) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await shareMealText(current.shareText);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('無法開啟系統分享，可先複製清單。')));
    }
  }

  Future<void> _edit(BuildContext context, QuickMeal original) async {
    final updated = await openPage<QuickMeal>(
      context,
      QuickMealScreen(originalMeal: original),
    );
    if (updated != null &&
        context.mounted &&
        !original.hasSameSettlement(updated)) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(const SnackBar(content: Text('如果已分享舊清單，請重新分享')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final savedMeal = AppScope.of(context).data.quickMeals
        .where((saved) => saved.id == meal.id)
        .firstOrNull;
    final current = savedMeal ?? meal;
    final outgoing = current.transfers
        .where((t) => t.fromId == quickMealSelfId)
        .toList();
    final shareFirst =
        outgoing.isEmpty &&
        current.transfers.any((t) => t.toId == quickMealSelfId);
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
            TextButton(
              onPressed: () => _edit(context, savedMeal),
              child: const Text('編輯這餐'),
            ),
        ],
      ),
      body: PageBody(
        children: [
          _PersonalSummary(
            meal: current,
            saved: savedMeal != null,
            onShare: shareFirst ? () => _share(context, current) : null,
          ),
          const SizedBox(height: 12),
          if (savedMeal != null && savedMeal.selfShare > 0)
            _PersonalExpenseAction(
              key: ValueKey(savedMeal.id),
              meal: savedMeal,
            ),
          if (outgoing.isNotEmpty)
            _MealBankActions(
              key: ValueKey(
                jsonEncode([
                  for (final t in outgoing) [t.toId, t.amount],
                ]),
              ),
              amounts: {for (final t in outgoing) t.toId: t.amount},
              recipients: {
                for (final t in outgoing) t.toId: current.people[t.toId]!,
              },
            ),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (!shareFirst)
                OutlinedButton.icon(
                  key: const ValueKey('meal-share-list'),
                  onPressed: () => _share(context, current),
                  icon: const Icon(Icons.share_outlined),
                  label: const Text('分享分帳清單'),
                ),
              TextButton.icon(
                onPressed: () => _copy(context, current),
                icon: const Icon(Icons.copy),
                label: const Text('複製清單'),
              ),
            ],
          ),
          MealBreakdown(meal: current),
        ],
      ),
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
    } catch (_) {
      error = recorded ? '無法記入我的支出，請再試一次。' : '無法取消記帳，請再試一次。';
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
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 4,
        children: [
          LedgerAmount('你的餐費 ${Money.format(widget.meal.selfShare)}'),
          if (widget.meal.recordedAsPersonalExpense)
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Semantics(liveRegion: true, child: const Text('已記入我的支出')),
                TextButton(
                  onPressed: _busy ? null : () => _record(false),
                  child: const Text('取消記帳'),
                ),
              ],
            )
          else
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _record(true),
              icon: const Icon(Icons.receipt_long_outlined),
              label: const Text('記入我的支出'),
            ),
        ],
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

class _PersonalSummary extends StatelessWidget {
  const _PersonalSummary({
    required this.meal,
    this.onShare,
    this.example = false,
    this.saved = false,
  });
  final QuickMeal meal;
  final VoidCallback? onShare;
  final bool example, saved;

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
    final recipient = outgoing.length == 1
        ? meal.people[outgoing.single.toId]
        : null;
    // 長姓名置於金額下方，放大字體時也能先看到要付多少。
    final nameInHeading =
        recipient != null &&
        recipient.characters.length <= 12 &&
        !(MediaQuery.sizeOf(context).width < 400 &&
            MediaQuery.textScalerOf(context).scale(20) > 28);
    final foreground = theme.colorScheme.onPrimaryContainer;
    Widget heading(String text, {required bool first}) => Semantics(
      container: true,
      header: true,
      key: first ? const ValueKey('meal-personal-summary') : null,
      child: LedgerAmount(text, prominent: true, color: foreground),
    );
    return Card(
      color: theme.colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (outgoing.isNotEmpty) ...[
              heading(
                nameInHeading
                    ? '你要轉給$recipient ${Money.format(outgoingTotal)}'
                    : '你要轉出 ${Money.format(outgoingTotal)}',
                first: true,
              ),
              if (!nameInHeading)
                for (final transfer in outgoing)
                  LedgerAmount.detail(
                    '轉給${meal.people[transfer.toId]} ${Money.format(transfer.amount)}',
                  ),
            ],
            if (incoming.isNotEmpty) ...[
              if (outgoing.isNotEmpty) const SizedBox(height: 12),
              heading(
                '這餐你應收 ${Money.format(incomingTotal)}',
                first: outgoing.isEmpty,
              ),
              for (final transfer in incoming)
                LedgerAmount.detail(
                  '${meal.people[transfer.fromId]} 要轉給你 ${Money.format(transfer.amount)}',
                ),
            ],
            if (outgoing.isEmpty && incoming.isEmpty) ...[
              heading('這餐你不用轉帳', first: true),
              Text('應轉金額 ${Money.format(0)}'),
            ],
            const SizedBox(height: 12),
            LedgerAmount.detail(
              '本餐 ${Money.format(meal.total)} · ${meal.people.length} 人平分 · ${meal.payerNames} 先付',
              color: foreground,
            ),
            if (saved)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Icon(
                      Icons.check_circle_outline,
                      size: 18,
                      color: foreground,
                    ),
                    Text(
                      '已儲存',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: foreground,
                      ),
                    ),
                    Text(
                      _mealDate(meal.createdAt),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: foreground,
                      ),
                    ),
                  ],
                ),
              ),
            if (outgoing.isNotEmpty) ...[
              const SizedBox(height: 16),
              if (example) ...[
                FilledButton.icon(
                  onPressed: null,
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('選擇我的轉帳 App'),
                ),
                const SizedBox(height: 6),
                const Text('這是示意按鈕。自己分帳時，可從這裡選擇轉帳 App。'),
              ] else ...[
                const BankOpenActions(primary: true),
                const SizedBox(height: 6),
                Text(
                  '請到轉帳 App 確認付款。開啟 App 不會登記還款。',
                  style: theme.textTheme.bodySmall?.copyWith(color: foreground),
                ),
              ],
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
      ),
    );
  }
}

class _MealBankActions extends StatefulWidget {
  const _MealBankActions({
    super.key,
    required this.recipients,
    required this.amounts,
  });
  final Map<String, int> amounts;
  final Map<String, String> recipients;

  @override
  State<_MealBankActions> createState() => _MealBankActionsState();
}

class _MealBankActionsState extends State<_MealBankActions> {
  bool _busy = false;
  String? _status;

  Future<void> _run(
    Future<String?> Function() action, {
    required String onFailure,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    String? status;
    try {
      status = await action();
    } catch (_) {
      status = onFailure;
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _status = status;
      });
    }
  }

  Future<void> _copy(String friendId) {
    final repo = AppScope.of(context).repo;
    return _run(() async {
      final number = await repo.readFriendAccount(friendId);
      if (number == null) return '尚未儲存收款帳號。';
      if (!mounted) return null;
      await BankLauncher.copyAccount(number);
      return widget.recipients.length == 1
          ? '已複製收款帳號'
          : '已複製${widget.recipients[friendId]}的收款帳號';
    }, onFailure: '無法複製帳號，請到常用朋友確認收款資料。');
  }

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context).data;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('轉帳資訊'),
        for (final recipient in widget.recipients.entries)
          _recipientAccount(recipient, data.friends),
        if (_status != null) Semantics(liveRegion: true, child: Text(_status!)),
      ],
    );
  }

  Widget _recipientAccount(
    MapEntry<String, String> recipient,
    List<SavedFriend> friends,
  ) {
    final friend = friends.where((f) => f.id == recipient.key).firstOrNull;
    final hasAccount = friend?.bankCode != null && friend?.lastFour != null;
    final summary = hasAccount ? friendAccountSummary(friend!) : '尚未儲存收款帳號';
    final several = widget.recipients.length > 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (several)
          LedgerAmount(
            '${recipient.value} · ${Money.format(widget.amounts[recipient.key]!)}',
          ),
        Text(summary),
        CopyTransferButton(
          name: recipient.value,
          amount: widget.amounts[recipient.key],
          friend: friend,
        ),
        if (hasAccount)
          TextButton.icon(
            key: ValueKey(
              several
                  ? 'meal-bank-copy-${recipient.key}'
                  : 'meal-bank-copy-account',
            ),
            onPressed: _busy ? null : () => _copy(recipient.key),
            icon: const Icon(Icons.copy),
            label: Text(several ? '複製${recipient.value}的收款帳號' : '複製收款帳號'),
          ),
      ],
    );
  }
}

class MealBreakdown extends StatelessWidget {
  const MealBreakdown({
    super.key,
    required this.meal,
    this.insidePreview = false,
  });

  final QuickMeal meal;
  final bool insidePreview;

  @override
  Widget build(BuildContext context) {
    final transfers = meal.transfers;
    final balances = meal.balances;
    final showCashDetails =
        !insidePreview ||
        meal.payments.length > 1 ||
        meal.changeReceived.isNotEmpty;
    final shares = [
      for (final person in meal.people.entries)
        _AmountLine(
          key: ValueKey('meal-share-${person.key}'),
          label: person.value,
          amount: meal.shares[person.key]!,
          detail: showCashDetails
              ? _cashDetails(person.key, balances[person.key]!)
              : null,
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (insidePreview) ...[const SectionTitle('每人分攤'), ...shares],
        const SectionTitle('全桌應轉清單'),
        if (transfers.isEmpty)
          const Text('這一餐沒有需要轉帳的款項。')
        else
          for (final transfer in transfers)
            _AmountLine(
              key: ValueKey((transfer.fromId, transfer.toId)),
              label:
                  '${meal.people[transfer.fromId]} → ${meal.people[transfer.toId]}',
              spokenLabel:
                  '${meal.people[transfer.fromId]}轉給${meal.people[transfer.toId]}',
              amount: transfer.amount,
            ),
        if (!insidePreview) ...[
          const SizedBox(height: 12),
          ExpansionTile(
            key: const PageStorageKey<String>('meal-share-details'),
            title: const Text('實付與找零明細'),
            subtitle: const Text('查看每人分攤、交付、找零與實墊金額'),
            children: shares,
          ),
        ],
      ],
    );
  }

  String _cashDetails(String id, int balance) {
    final paid = meal.payments[id] ?? 0;
    final change = meal.changeReceived[id] ?? 0;
    final position = balance == 0
        ? '已結清'
        : '${balance > 0 ? '應收' : '應付'} ${Money.format(balance.abs())}';
    return '交付 ${Money.format(paid)} · 找零 ${Money.format(change)}\n'
        '實墊 ${Money.format(meal.netPaidBy(id))} · $position';
  }
}

class _AmountLine extends StatelessWidget {
  const _AmountLine({
    super.key,
    required this.label,
    required this.amount,
    this.detail,
    this.spokenLabel,
  });
  final String label;
  final int amount;
  final String? detail, spokenLabel;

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
                Text(label, semanticsLabel: spokenLabel),
                LedgerAmount(Money.format(amount)),
              ],
            ),
            if (detail != null)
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

String _mealDate(DateTime date) {
  final local = date.toLocal();
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '${shortDate(local)} $hour:$minute';
}

enum _MealPeriod {
  all('全部'),
  week('最近 7 天'),
  month('本月');

  const _MealPeriod(this.label);
  final String label;
}

class QuickMealHistoryScreen extends StatefulWidget {
  const QuickMealHistoryScreen({super.key});
  @override
  State<QuickMealHistoryScreen> createState() => _QuickMealHistoryScreenState();
}

class _QuickMealHistoryScreenState extends State<QuickMealHistoryScreen> {
  final _search = TextEditingController();
  _MealPeriod _period = _MealPeriod.all;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _clear() {
    setState(() {
      _search.clear();
      _period = _MealPeriod.all;
    });
  }

  List<QuickMeal> _matches(List<QuickMeal> meals) {
    final query = _search.text.trim().toLowerCase();
    int? amount;
    if (query.isNotEmpty) {
      try {
        amount = Money.parseTwd(_search.text);
      } on FormatException {
        /* A name need not be a valid amount. */
      }
    }
    final now = DateTime.now();
    // Local calendar boundaries include today, even across a clock change.
    final range = switch (_period) {
      _MealPeriod.all => null,
      _MealPeriod.week => (
        DateTime(now.year, now.month, now.day - 6),
        DateTime(now.year, now.month, now.day + 1),
      ),
      _MealPeriod.month => (
        DateTime(now.year, now.month),
        DateTime(now.year, now.month + 1),
      ),
    };
    return meals.where((meal) {
      if (range != null &&
          (meal.createdAt.isBefore(range.$1) ||
              !meal.createdAt.isBefore(range.$2))) {
        return false;
      }
      return query.isEmpty ||
          meal.total == amount ||
          meal.people.values.any((name) => name.toLowerCase().contains(query));
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final meals = AppScope.of(context).data.quickMeals;
    final matches = _matches(meals);
    return Scaffold(
      appBar: AppBar(title: const Text('聚餐紀錄')),
      body: PageBody(
        key: const PageStorageKey('meal-history'),
        children: [
          TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              labelText: '搜尋朋友或金額',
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
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final period in _MealPeriod.values)
                ChoiceChip(
                  label: Text(period.label),
                  selected: period == _period,
                  onSelected: (_) => setState(() => _period = period),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (meals.isEmpty)
            const EmptyCard(
              Icons.restaurant_outlined,
              '尚無聚餐紀錄',
              '儲存第一餐後，即可在這裡回看分攤與應轉清單。',
            )
          else if (matches.isEmpty)
            EmptyCard(
              Icons.search_off,
              '找不到符合的聚餐',
              '試試其他朋友姓名、整桌金額或日期範圍。',
              action: OutlinedButton(
                onPressed: _clear,
                child: const Text('清除篩選'),
              ),
            ),
          for (final meal in matches)
            QuickMealHistoryTile(key: ValueKey(meal.id), meal: meal),
        ],
      ),
    );
  }
}

class QuickMealHistoryTile extends StatelessWidget {
  const QuickMealHistoryTile({super.key, required this.meal});
  final QuickMeal meal;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ListTile(
        key: ValueKey('meal-history-${meal.id}'),
        title: LedgerAmount(
          '${Money.format(meal.total)} · ${meal.people.length} 人平分',
        ),
        subtitle: Text(
          '${_mealDate(meal.createdAt)}\n${meal.payerNames} 先付 · 已儲存',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () {
          FocusManager.instance.primaryFocus?.unfocus();
          openPage<void>(context, QuickMealResultScreen(meal: meal));
        },
      ),
      const Divider(height: 1),
    ],
  );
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
          const SectionTitle('這一餐怎麼分？'),
          Card(
            child: Column(
              children: [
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
