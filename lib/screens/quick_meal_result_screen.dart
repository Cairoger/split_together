import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../bank_apps.dart';
import '../bank_launcher.dart';
import '../domain.dart';
import '../meal_share.dart';
import '../state.dart';
import '../ui.dart';
import 'bank_screen.dart' show BankAppScreen;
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
    final selfCollects = (current.balances[quickMealSelfId] ?? 0) > 0;
    return Scaffold(
      appBar: AppBar(
        title: const Text('聚餐分帳結果'),
        actions: [
          if (savedMeal != null)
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
            onShare: selfCollects ? () => _share(context, current) : null,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (!selfCollects)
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
          if (savedMeal != null && savedMeal.selfShare > 0)
            _PersonalExpenseAction(
              key: ValueKey(savedMeal.id),
              meal: savedMeal,
            ),
          MealBreakdown(meal: current),
          const SizedBox(height: 12),
          Text(
            _mealDate(current.createdAt),
            style: Theme.of(context).textTheme.bodySmall,
          ),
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
          label: Text('記入我的支出 · ${Money.format(widget.meal.selfShare)}'),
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
  });
  final QuickMeal meal;
  final VoidCallback? onShare;
  final bool example;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final balance = meal.balances[quickMealSelfId] ?? 0;
    final transfers = meal.transfers;
    final outgoing = transfers
        .where((t) => t.fromId == quickMealSelfId)
        .toList();
    final incoming = transfers.where((t) => t.toId == quickMealSelfId);
    final hasBankEntry =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    final title = switch (outgoing.length) {
      1 =>
        '你要轉給${meal.people[outgoing.single.toId]} ${Money.format(outgoing.single.amount)}',
      > 1 => '你要轉出 ${Money.format(-balance)}',
      _ when balance > 0 => '你應收 ${Money.format(balance)}',
      _ => '這餐你不用轉帳',
    };
    return Card(
      color: theme.colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!example) ...[
              Text(
                '已儲存',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.onPrimaryContainer,
                ),
              ),
              const SizedBox(height: 4),
            ],
            Text(
              title,
              key: const ValueKey('meal-personal-summary'),
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
                color: theme.colorScheme.onPrimaryContainer,
              ),
            ),
            for (final transfer in incoming)
              Text(
                '${meal.people[transfer.fromId]} 要轉給你 ${Money.format(transfer.amount)}',
              ),
            if (outgoing.length > 1)
              for (final transfer in outgoing)
                Text(
                  '轉給${meal.people[transfer.toId]} ${Money.format(transfer.amount)}',
                ),
            const SizedBox(height: 8),
            Text(
              '本餐 ${Money.format(meal.total)} · ${meal.people.length} 人平分 · ${meal.payerNames} 先付',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onPrimaryContainer,
              ),
            ),
            if (outgoing.isNotEmpty && (example || hasBankEntry)) ...[
              const SizedBox(height: 16),
              if (example) ...[
                FilledButton.icon(
                  onPressed: null,
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('選擇我的轉帳 App'),
                ),
                const SizedBox(height: 6),
                const Text('這是示意按鈕。自己分帳時，可從這裡選擇轉帳 App。'),
              ] else
                _MealBankActions(
                  key: ValueKey(
                    jsonEncode([
                      for (final t in outgoing) [t.toId, t.amount],
                    ]),
                  ),
                  recipients: {
                    for (final t in outgoing) t.toId: meal.people[t.toId]!,
                  },
                ),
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
  const _MealBankActions({super.key, required this.recipients});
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
      await copyAccount(number);
      return widget.recipients.length == 1
          ? '已複製收款帳號'
          : '已複製${widget.recipients[friendId]}的收款帳號';
    }, onFailure: '無法複製帳號，請到常用朋友確認收款資料。');
  }

  Future<void> _launch(BankAppChoice? choice) => _run(() async {
    if (choice == null) {
      await openPage<void>(context, const BankAppScreen());
      return null;
    }
    if (!BankLauncher.supportsDirectOpen(choice)) {
      return await BankLauncher.openOfficialPage(choice)
          ? null
          : '無法開啟商店頁面，請手動打開銀行 App。';
    }
    if (await BankLauncher.open(choice) || !mounted) return null;
    if (!bankApps.any((bank) => bank.id == choice.id)) {
      return '無法開啟所選項目，請在「我的轉帳 App」重新選取。';
    }
    final viewStore = await confirmAction(
      context,
      '無法開啟${choice.label}',
      '請確認手機已安裝此 App。也可以前往官方商店頁面查看。',
      '前往商店',
    );
    if (!viewStore || !mounted) return null;
    return await BankLauncher.openOfficialPage(choice)
        ? null
        : '無法開啟商店頁面，請手動打開銀行 App。';
  }, onFailure: '無法開啟選定項目，請手動打開銀行 App。');

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context).data;
    final choice = data.bankApp;
    final launchLabel = choice == null
        ? '選擇我的轉帳 App'
        : choice.id.startsWith('ios-shortcut:')
        ? '開啟${choice.label}（捷徑）'
        : BankLauncher.supportsDirectOpen(choice)
        ? '開啟${choice.label}'
        : '從 App Store 查看${choice.label}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          key: const ValueKey('meal-bank-open'),
          onPressed: _busy ? null : () => _launch(choice),
          icon: const Icon(Icons.open_in_new),
          label: Text(launchLabel),
        ),
        const SizedBox(height: 6),
        const Text('請在轉帳 App 確認並完成付款。'),
        const SizedBox(height: 8),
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
        Text(several ? '${recipient.value} · $summary' : summary),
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
  const MealBreakdown({super.key, required this.meal});

  final QuickMeal meal;

  @override
  Widget build(BuildContext context) {
    final transfers = meal.transfers;
    final balances = meal.balances;
    final showCashDetails =
        meal.payments.length > 1 || meal.changeReceived.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('每人分攤'),
        Card(
          child: Column(
            children: [
              for (final person in meal.people.entries)
                _AmountLine(
                  key: ValueKey('meal-share-${person.key}'),
                  label: person.value,
                  amount: meal.shares[person.key]!,
                  detail: showCashDetails
                      ? _cashDetails(person.key, balances[person.key]!)
                      : null,
                ),
            ],
          ),
        ),
        const SectionTitle('全桌應轉清單'),
        if (transfers.isEmpty)
          const Text('這一餐沒有需要轉帳的款項。')
        else
          Card(
            child: Column(
              children: [
                for (final transfer in transfers)
                  _AmountLine(
                    key: ValueKey((transfer.fromId, transfer.toId)),
                    label:
                        '${meal.people[transfer.fromId]} → ${meal.people[transfer.toId]}',
                    amount: transfer.amount,
                  ),
              ],
            ),
          ),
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
  });
  final String label;
  final int amount;
  final String? detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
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
              Text(
                Money.format(amount),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ],
          ),
          if (detail != null)
            Text(detail!, style: Theme.of(context).textTheme.bodySmall),
        ],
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

class QuickMealHistoryScreen extends StatelessWidget {
  const QuickMealHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final meals = AppScope.of(context).data.quickMeals;
    return Scaffold(
      appBar: AppBar(title: const Text('聚餐紀錄')),
      body: PageBody(
        children: [
          if (meals.isEmpty)
            const EmptyCard(
              Icons.restaurant_outlined,
              '尚無聚餐紀錄',
              '儲存第一餐後，即可在這裡回看分攤與應轉清單。',
            ),
          for (final meal in meals) QuickMealHistoryTile(meal: meal),
        ],
      ),
    );
  }
}

class QuickMealHistoryTile extends StatelessWidget {
  const QuickMealHistoryTile({super.key, required this.meal});
  final QuickMeal meal;

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      key: ValueKey('meal-history-${meal.id}'),
      title: Text('${Money.format(meal.total)} · ${meal.people.length} 人平分'),
      subtitle: Text(
        '${_mealDate(meal.createdAt)}\n${meal.payerNames} 先付 · 已儲存',
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => openPage<void>(context, QuickMealResultScreen(meal: meal)),
    ),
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
                const ListTile(title: Text('今天有哪些人'), trailing: Text('我、小林')),
                const ListTile(title: Text('誰先付'), trailing: Text('小林')),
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
