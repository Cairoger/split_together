import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:material_ui/material_ui.dart';

import '../bank_apps.dart';
import '../bank_launcher.dart';
import '../domain.dart';
import '../state.dart';
import '../ui.dart';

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
          const Text('只搜尋內建名單，不檢查手機安裝狀態。按下「開啟銀行 App」才會嘗試開啟。'),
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
              title: Text(b.label),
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
  const BankOpenActions({super.key, this.primary = false});
  final bool primary;
  @override
  State<BankOpenActions> createState() => _BankOpenActionsState();
}

class _BankOpenActionsState extends State<BankOpenActions> {
  bool busy = false;
  String? status;
  static const failed = '無法開啟指定的銀行 App。請確認已安裝，或複製轉帳資訊後自行開啟。';
  Future<void> act(BankAppChoice? choice) async {
    if (busy) return;
    setState(() {
      busy = true;
      status = null;
    });
    String? message;
    try {
      if (choice == null) {
        if (BankLauncher.android) {
          await _chooseBank(context, adding: false);
        } else {
          await openPage<void>(context, const BankAppScreen());
        }
      } else {
        final opened =
            BankLauncher.ios && !BankLauncher.supportsDirectOpen(choice)
            ? await BankLauncher.openOfficialPage(choice)
            : await BankLauncher.open(choice);
        if (!opened) message = failed;
      }
    } catch (_) {
      message = choice == null ? '無法儲存銀行選擇，請再試一次。' : failed;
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
        ? '開啟銀行 App'
        : choice.id.startsWith('ios-shortcut:')
        ? '執行捷徑：${choice.label}'
        : BankLauncher.supportsDirectOpen(choice)
        ? '開啟${choice.label}'
        : '從 App Store 查看${choice.label}';
    final press = busy ? null : () => act(choice);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (BankLauncher.android && choice != null)
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Text('預設 · ${choice.label}'),
              TextButton(
                onPressed: busy ? null : () => act(null),
                child: const Text('切換銀行'),
              ),
            ],
          ),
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
        if (status != null) Semantics(liveRegion: true, child: Text(status!)),
      ],
    );
  }
}

class CopyTransferButton extends StatefulWidget {
  const CopyTransferButton({
    super.key,
    required this.name,
    required this.amount,
    required this.friend,
  });
  final String name;
  final int? amount;
  final SavedFriend? friend;
  @override
  State<CopyTransferButton> createState() => _CopyTransferButtonState();
}

class _CopyTransferButtonState extends State<CopyTransferButton> {
  bool busy = false;
  String? status;
  Future<void> copy() async {
    if (busy || widget.amount == null) return;
    final repo = AppScope.of(context).repo;
    final friend = widget.friend;
    final lines = ['轉給${widget.name} ${Money.format(widget.amount!)}'];
    setState(() {
      busy = true;
      status = null;
    });
    String message;
    try {
      if (BankLauncher.android &&
          friend != null &&
          friend.bankCode != null &&
          friend.lastFour != null) {
        final account = await repo.readFriendAccount(friend.id);
        if (!mounted) return;
        if (account == null) throw StateError('missing');
        lines.add('${bankLabel(friend.bankCode!)} $account');
      }
      await BankLauncher.copyTransferInfo(lines.join('\n'));
      message = lines.length > 1 ? '已複製轉帳資訊，含收款帳號。' : '已複製收款人與金額。';
    } catch (_) {
      message = '無法複製轉帳資訊，請確認收款資料後再試一次。';
    }
    if (mounted) {
      setState(() {
        busy = false;
        status = message;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TextButton.icon(
        onPressed: busy || widget.amount == null ? null : copy,
        icon: const Icon(Icons.copy_outlined),
        label: const Text('複製轉帳資訊'),
      ),
      if (BankLauncher.android && widget.friend?.lastFour != null)
        const Text('複製轉帳資訊會包含完整收款帳號，請留意剪貼簿。'),
      if (status != null) Semantics(liveRegion: true, child: Text(status!)),
    ],
  );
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
          const Text('只在這台裝置記住你選的銀行，不掃描手機、不綁定帳戶。預設銀行可在分帳結果切換。'),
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
          for (final b in favorites)
            ListTile(
              title: Text(b.label),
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
                leading: const Icon(Icons.account_balance_outlined),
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

class RecipientBankCard extends StatefulWidget {
  const RecipientBankCard({
    super.key,
    required this.member,
    required this.amount,
  });
  final int? amount;
  final Member member;
  @override
  State<RecipientBankCard> createState() => _RecipientBankCardState();
}

class _RecipientBankCardState extends State<RecipientBankCard> {
  bool busy = false;
  String? status;

  Future<void> copy(String id) async {
    if (busy) return;
    final repository = AppScope.of(context).repo;
    setState(() {
      busy = true;
      status = null;
    });
    try {
      final number = await repository.readFriendAccount(id);
      if (number == null) throw StateError('missing');
      if (!mounted) return;
      await BankLauncher.copyAccount(number);
      if (mounted) setState(() => status = '已複製收款帳號');
    } catch (_) {
      if (mounted) setState(() => status = '無法複製帳號，請到常用朋友確認收款資料。');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context).data;
    final friend = data.friends
        .where((f) => f.id == widget.member.friendId)
        .firstOrNull;
    final bankCode = friend?.bankCode;
    final lastFour = friend?.lastFour;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${widget.member.name}的收款資料',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              bankCode != null && lastFour != null
                  ? '${bankLabel(bankCode)} · 末四碼 $lastFour'
                  : '尚未儲存收款帳號',
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (friend != null && lastFour != null)
                  OutlinedButton.icon(
                    onPressed: busy ? null : () => copy(friend.id),
                    icon: const Icon(Icons.copy),
                    label: const Text('複製收款帳號'),
                  ),
                CopyTransferButton(
                  key: ValueKey(widget.amount),
                  name: widget.member.name,
                  amount: widget.amount,
                  friend: friend,
                ),
              ],
            ),
            const BankOpenActions(),
            if (status != null)
              Semantics(liveRegion: true, child: Text(status!)),
            const SizedBox(height: 6),
            const Text('實際轉帳後，再於下方儲存還款紀錄。'),
          ],
        ),
      ),
    );
  }
}
