import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:material_ui/material_ui.dart';

import '../bank_apps.dart';
import '../bank_launcher.dart';
import '../domain.dart';
import '../state.dart';
import '../ui.dart';
import '../warm_ui.dart';

String get bankSettingsTitle => BankLauncher.android ? '常用轉帳 App' : '我的轉帳 App';

extension BankPreferences on AppData {
  BankAppChoice? get selectedBank =>
      BankLauncher.android ? knownBank(bankApp?.id) : bankApp;
  List<BankAppChoice> get favorites => [
    for (final bank in bankApps)
      if (favoriteBankIds.contains(bank.id) || selectedBank?.id == bank.id)
        bank,
  ];
}

Future<void> _saveBanks(
  AppController c,
  BankAppChoice? selected,
  Iterable<String> ids,
) => c.change((r) => r.setBankApp(selected, favorites: ids.toSet().toList()));

Future<void> _chooseBank(BuildContext context, {required bool adding}) async {
  final c = AppScope.of(context);
  final picked = await Navigator.of(context).push<BankAppChoice>(
    MaterialPageRoute(
      builder: (_) => _BankPicker(data: c.data, adding: adding),
    ),
  );
  if (picked == null || !context.mounted) return;
  final current = c.data.selectedBank;
  await _saveBanks(c, adding && current != null ? current : picked, [
    for (final b in c.data.favorites) b.id,
    picked.id,
  ]);
}

class _BankPicker extends StatefulWidget {
  const _BankPicker({required this.data, required this.adding});
  final AppData data;
  final bool adding;
  @override
  State<_BankPicker> createState() => _BankPickerState();
}

class _BankPickerState extends State<_BankPicker> {
  String query = '';

  String normalize(String value) =>
      value.toLowerCase().replaceAll('臺', '台').replaceAll(RegExp(r'\s+'), '');
  @override
  Widget build(BuildContext context) {
    final favorites = widget.data.favorites;
    final matches =
        [
              if (!widget.adding) ...favorites,
              ...bankApps.where((b) => !favorites.contains(b)),
            ]
            .where(
              (b) => normalize(
                '${b.label} ${b.label.replaceAll("行動", "")} ${bankSearchTerms(b)}',
              ).contains(query),
            )
            .toList();
    return Scaffold(
      appBar: AppBar(title: Text(widget.adding ? '新增銀行' : '選擇轉帳銀行')),
      body: PageBody(
        children: [
          Text(
            widget.adding && widget.data.selectedBank != null
                ? '點選銀行加入常用名單，保留目前預設。'
                : '點選銀行即可加入常用名單並設為預設。',
          ),
          const Text('只搜尋內建名單，不檢查手機安裝狀態。按下開啟按鈕才會嘗試開啟。'),
          const SizedBox(height: 16),
          TextField(
            decoration: const InputDecoration(
              labelText: '搜尋銀行或代碼',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (v) => setState(() => query = normalize(v)),
          ),
          if (matches.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Text('找不到符合的銀行。可複製轉帳資訊後自行開啟銀行 App。'),
            ),
          for (final b in matches)
            ListTile(
              leading: const TableIcon(Icons.account_balance_outlined),
              title: Text(
                b.label,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              subtitle: Text(
                [
                  bankSearchTerms(b),
                  if (b == widget.data.selectedBank)
                    '預設'
                  else if (favorites.contains(b))
                    '常用',
                ].join(' · '),
              ),
              onTap: () => Navigator.pop(context, b),
            ),
        ],
      ),
    );
  }
}

class BankOpenActions extends StatefulWidget {
  const BankOpenActions({
    super.key,
    this.primary = false,
    required this.transferInfo,
  });
  final Widget transferInfo;
  final bool primary;
  @override
  State<BankOpenActions> createState() => _BankOpenActionsState();
}

class _BankOpenActionsState extends State<BankOpenActions> {
  bool busy = false;
  String? status;
  Future<void> showTransferInfo() => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('轉帳資訊'),
      scrollable: true,
      content: widget.transferInfo,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('返回'),
        ),
      ],
    ),
  );

  Future<void> act(BankAppChoice? choice) async {
    if (busy) return;
    setState(() {
      busy = true;
      status = null;
    });
    String? message;
    final official =
        choice != null &&
        BankLauncher.ios &&
        !BankLauncher.supportsDirectOpen(choice);
    final failure = choice == null
        ? '無法儲存銀行選擇，請再試一次。'
        : official
        ? '無法開啟銀行官方頁面。可查看轉帳資訊後自行開啟銀行 App。'
        : '無法開啟指定的銀行 App。可查看轉帳資訊後自行開啟，或切換銀行。';
    try {
      if (choice == null) {
        if (BankLauncher.android) {
          await _chooseBank(context, adding: false);
        } else {
          await openPage<void>(context, const BankAppScreen());
        }
      } else {
        final opened = official
            ? await BankLauncher.openOfficialPage(choice)
            : await BankLauncher.open(choice);
        if (!opened) message = failure;
      }
    } catch (_) {
      message = failure;
    }
    if (mounted) {
      setState(() {
        busy = false;
        status = message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!BankLauncher.android && !BankLauncher.ios) {
      return const Text('此平台不支援直接開啟，請複製轉帳資訊後自行開啟銀行 App。');
    }
    final choice = AppScope.of(context).data.selectedBank;
    final label = choice == null
        ? '選擇我的轉帳 App'
        : BankLauncher.android
        ? '開啟我的${choice.label} App'
        : choice.id.startsWith('ios-shortcut:')
        ? '執行捷徑：${choice.label}'
        : BankLauncher.supportsDirectOpen(choice)
        ? '開啟${choice.label}'
        : '從 App Store 查看${choice.label}';
    final press = busy ? null : () => act(choice);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 24),
        const SectionTitle('我的轉帳 App'),
        const Text('請用自己的銀行 App 轉帳。切換銀行不會變更收款資料。若沒有支援的銀行，可複製資訊後自行開啟。'),
        const SizedBox(height: 8),
        if (widget.primary)
          FilledButton.icon(
            key: const ValueKey('meal-bank-open'),
            onPressed: press,
            icon: const Icon(Icons.open_in_new),
            label: Text(label),
          )
        else
          OutlinedButton.icon(
            onPressed: press,
            icon: const Icon(Icons.open_in_new),
            label: Text(label),
          ),
        if (status != null) ...[
          Semantics(
            container: true,
            liveRegion: true,
            child: Text(
              status!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
          TextButton(onPressed: showTransferInfo, child: const Text('查看轉帳資訊')),
        ],
        if (status != null || (BankLauncher.android && choice != null))
          TextButton(
            onPressed: busy ? null : () => act(null),
            child: Text(status == null ? '切換我的銀行' : '切換銀行'),
          ),
      ],
    );
  }
}

/// Shared by meal results and group repayments. The destination comes only
/// from this recipient's stable ID, never from the user's own launch choice.
class RecipientTransferActions extends StatefulWidget {
  const RecipientTransferActions({
    super.key,
    required this.name,
    required this.amount,
    required this.friendId,
    this.accountKey,
  });
  final String name;
  final int? amount;
  final String? friendId;
  final Key? accountKey;

  @override
  State<RecipientTransferActions> createState() =>
      _RecipientTransferActionsState();
}

class _RecipientTransferActionsState extends State<RecipientTransferActions> {
  bool busy = false;
  String? status;

  bool _hasAccount(SavedFriend? friend) =>
      friend?.bankCode != null && friend?.lastFour != null;

  bool _includeAccount(SavedFriend? friend) =>
      BankLauncher.android && _hasAccount(friend);

  Future<void> copy(SavedFriend? recipient, {required bool accountOnly}) async {
    final amount = widget.amount;
    if (busy || (!accountOnly && amount == null)) return;
    final repo = AppScope.of(context).repo;
    final name = widget.name;
    setState(() {
      busy = true;
      status = null;
    });
    String message;
    try {
      // Read the full account only on explicit copy. Android uses a sensitive
      // clip for combined details. Other platforms retain their original flow.
      String? number;
      if (accountOnly || _includeAccount(recipient)) {
        number = await repo.readFriendAccount(recipient!.id);
        if (!mounted) return;
        if (number == null || number.isEmpty) throw StateError('missing');
      }
      if (accountOnly) {
        await BankLauncher.copyAccount(number!);
        message = '已複製$name的收款帳號。';
      } else {
        final text = [
          '轉給$name ${Money.format(amount!)}',
          if (number != null) '${bankLabel(recipient!.bankCode!)} $number',
        ].join('\n');
        await BankLauncher.copyTransferInfo(text);
        message = number == null ? '已複製$name的姓名與金額。' : '已複製$name的轉帳資訊，含收款帳號。';
      }
    } catch (_) {
      message = '無法複製$name的資料，請確認收款資訊後再試一次。';
    }
    if (mounted) {
      setState(() {
        busy = false;
        status = message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final friend = AppScope.of(context).data.friends
        .where((f) => f.id == widget.friendId)
        .firstOrNull;
    final hasAccount = _hasAccount(friend);
    final includeAccount = _includeAccount(friend);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          hasAccount
              ? '${bankLabel(friend!.bankCode!)} · 末四碼 ${friend.lastFour}'
              : '尚未儲存收款帳號',
        ),
        if (!hasAccount) const Text('轉帳前請向朋友確認收款帳號。'),
        if (includeAccount)
          Text(
            '複製轉帳資訊會包含完整收款帳號，請留意剪貼簿。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            TextButton.icon(
              onPressed: busy || widget.amount == null
                  ? null
                  : () => copy(friend, accountOnly: false),
              icon: const Icon(Icons.copy_outlined),
              label: Semantics(
                hint: [
                  if (widget.amount != null) Money.format(widget.amount!),
                  if (includeAccount)
                    '含${bankLabel(friend!.bankCode!)}帳號，末四碼 ${friend.lastFour}',
                ].join('，'),
                child: includeAccount
                    ? Text('複製${widget.name}的轉帳資訊')
                    : Text('複製姓名與金額', semanticsLabel: '複製${widget.name}的姓名與金額'),
              ),
            ),
            if (hasAccount)
              TextButton.icon(
                key: widget.accountKey,
                onPressed: busy ? null : () => copy(friend, accountOnly: true),
                icon: const Icon(Icons.copy),
                label: Semantics(
                  hint:
                      '${bankLabel(friend!.bankCode!)}，末四碼 ${friend.lastFour}',
                  child: Text('複製${widget.name}的收款帳號'),
                ),
              ),
          ],
        ),
        if (status != null)
          Semantics(container: true, liveRegion: true, child: Text(status!)),
      ],
    );
  }
}

class BankAppScreen extends StatefulWidget {
  const BankAppScreen({super.key});

  @override
  State<BankAppScreen> createState() => _BankAppScreenState();
}

class _BankAppScreenState extends State<BankAppScreen> {
  bool busy = false;
  String? error;
  Future<void> updateBanks(Future<void> Function() operation) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await operation();
    } catch (_) {
      error = '無法儲存常用銀行，請再試一次。';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> select(
    Future<BankAppChoice?> Function() choose, {
    bool allowClear = false,
  }) async {
    if (busy) return;
    final c = AppScope.of(context);
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final choice = await choose();
      if ((choice == null && !allowClear) || !mounted) return;
      await c.change((r) => r.setBankApp(choice));
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) setState(() => error = '無法選取或儲存轉帳 App，請再試一次。');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<BankAppChoice?> shortcut() async {
    String name = '';
    final existing = AppScope.of(context).data.bankApp;
    if (existing != null && existing.id.startsWith('ios-shortcut:')) {
      name = existing.id.substring('ios-shortcut:'.length);
    }
    return showDialog<BankAppChoice>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          final trimmed = name.trim();
          final valid =
              trimmed.isNotEmpty &&
              trimmed.runes.length <= 100 &&
              !RegExp(r'[\x00-\x1F\x7F]').hasMatch(trimmed);
          return AlertDialog(
            scrollable: true,
            title: const Text('使用我的捷徑'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  '先在 iPhone「捷徑」新增「打開 App」動作，選擇你的銀行 App，再於此填入相同的捷徑名稱。',
                ),
                const SizedBox(height: 12),
                TextFormField(
                  initialValue: name,
                  maxLength: 100,
                  onChanged: (v) => update(() => name = v),
                  decoration: const InputDecoration(labelText: '捷徑名稱'),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: valid
                    ? () => Navigator.pop(
                        ctx,
                        BankAppChoice(
                          id: 'ios-shortcut:$trimmed',
                          label: trimmed,
                        ),
                      )
                    : null,
                child: const Text('使用捷徑'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _androidPicker() {
    final c = AppScope.of(context);
    final favorites = c.data.favorites;
    final selected = c.data.selectedBank;
    return Scaffold(
      appBar: AppBar(title: Text(bankSettingsTitle)),
      body: PageBody(
        children: [
          const WarmPanel(
            child: Row(
              children: [
                Icon(Icons.verified_user_outlined, size: 30),
                SizedBox(width: 14),
                Expanded(
                  child: Text('只在這台裝置記住你選的銀行，不掃描手機、不綁定帳戶。預設銀行可在分帳結果切換。'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: busy || favorites.length == bankApps.length
                ? null
                : () => updateBanks(() => _chooseBank(context, adding: true)),
            icon: const Icon(Icons.add),
            label: const Text('新增銀行'),
          ),
          if (error != null)
            Semantics(
              liveRegion: true,
              child: Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (favorites.isEmpty) const SectionTitle('尚未新增常用銀行'),
          const SizedBox(height: 12),
          for (final b in favorites)
            ListTile(
              leading: const TableIcon(Icons.account_balance_outlined),
              title: Text(
                b.label,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              selected: b == selected,
              shape: const RoundedRectangleBorder(
                borderRadius: LedgerStyle.radius,
              ),
              subtitle: b == selected
                  ? const Text('預設銀行')
                  : Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: busy
                            ? null
                            : () => updateBanks(
                                () => _saveBanks(
                                  c,
                                  b,
                                  favorites.map((v) => v.id),
                                ),
                              ),
                        child: const Text('設為預設'),
                      ),
                    ),
              trailing: IconButton(
                tooltip: '移除${b.label}',
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: busy
                    ? null
                    : () => updateBanks(
                        () => _saveBanks(c, b == selected ? null : selected, [
                          for (final other in favorites)
                            if (other != b) other.id,
                        ]),
                      ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = AppScope.of(context).data.bankApp;
    if (BankLauncher.android) return _androidPicker();
    final choices = [
      ...bankApps,
      if (current != null && !bankApps.any((b) => b.id == current.id)) current,
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('我的轉帳 App')),
      body: PageBody(
        children: [
          const Text('選擇你自己用來轉帳的 App。朋友的收款銀行可以不同。'),
          const SectionTitle('選擇 App'),
          for (final choice in choices)
            Card(
              child: ListTile(
                title: Text(choice.label),
                selected: choice.id == current?.id,
                leading: const TableIcon(Icons.account_balance_outlined),
                trailing: choice.id == current?.id
                    ? const Icon(Icons.check, semanticLabel: '已選取')
                    : null,
                subtitle:
                    defaultTargetPlatform == TargetPlatform.iOS &&
                        !BankLauncher.supportsDirectOpen(choice)
                    ? const Text('從 App Store 開啟，或使用自己的捷徑')
                    : null,
                onTap: busy ? null : () => select(() async => choice),
              ),
            ),
          if (defaultTargetPlatform == TargetPlatform.iOS)
            ListTile(
              leading: const Icon(Icons.launch),
              title: const Text('使用我的捷徑'),
              onTap: busy ? null : () => select(shortcut),
            ),
          if (current != null)
            TextButton(
              onPressed: busy
                  ? null
                  : () => select(() async => null, allowClear: true),
              child: const Text('清除預設選擇'),
            ),
          if (error != null)
            Semantics(
              liveRegion: true,
              child: Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    );
  }
}

class RecipientBankCard extends StatelessWidget {
  const RecipientBankCard({
    super.key,
    required this.member,
    required this.amount,
  });
  final int? amount;
  final Member member;
  @override
  Widget build(BuildContext context) {
    final transferInfo = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LedgerAmount(
          amount == null
              ? '${member.name}的收款資料'
              : '轉給${member.name} ${Money.format(amount!)}',
        ),
        const SizedBox(height: 6),
        RecipientTransferActions(
          key: ValueKey((member.id, amount)),
          name: member.name,
          amount: amount,
          friendId: member.friendId,
        ),
      ],
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            transferInfo,
            BankOpenActions(transferInfo: transferInfo),
            const SizedBox(height: 6),
            const Text('實際轉帳後，再於下方儲存還款紀錄。'),
          ],
        ),
      ),
    );
  }
}
