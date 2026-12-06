import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../domain.dart';
import '../state.dart';
import '../ui.dart';
import 'backup_screen.dart';
import 'bank_screen.dart';
import 'friends_screen.dart';
import 'expense_screens.dart';
import 'group_screens.dart';
import 'personal_expenses_view.dart';
import 'quick_meal_result_screen.dart';
import 'quick_meal_screen.dart';

List<Ledger> _recentGroups(AppData data) =>
    [...data.groups]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

Future<void> _createGroup(BuildContext context) async {
  final id = await openPage<String>(context, const GroupFormScreen());
  if (id != null && context.mounted) {
    await openPage(context, GroupScreen(groupId: id));
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int tab = 0;
  bool archived = false;

  Future<void> quickExpense(List<Ledger> active) async {
    if (active.isEmpty) {
      final id = await openPage<String>(context, const GroupFormScreen());
      if (id != null && mounted) {
        await openPage(context, ExpenseFormScreen(groupId: id));
      }
      return;
    }
    final id = active.length == 1
        ? active.first.id
        : await showModalBottomSheet<String>(
            context: context,
            showDragHandle: true,
            useSafeArea: true,
            builder: (ctx) => ListView(
              shrinkWrap: true,
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Semantics(header: true, child: const Text('選擇記帳群組')),
                ),
                for (final g in active)
                  ListTile(
                    leading: Icon(categoryIcon(g.category)),
                    title: Text(g.name),
                    onTap: () => Navigator.pop(ctx, g.id),
                  ),
              ],
            ),
          );
    if (id != null && mounted) {
      await openPage(context, ExpenseFormScreen(groupId: id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context).data;
    final groups = _recentGroups(data);
    final active = groups.where((g) => !g.archived).toList();
    final visible = groups.where((g) => g.archived == archived).toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(
          [appName, '群組帳本', '我的支出', '設定'][tab],
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          if (tab == 1)
            IconButton(
              tooltip: '新增群組',
              onPressed: () => _createGroup(context),
              icon: const Icon(Icons.group_add_outlined),
            ),
          const SizedBox(width: 6),
        ],
      ),
      body: switch (tab) {
        0 => PageBody(
          key: const PageStorageKey('home-overview'),
          children: [
            FilledButton(
              onPressed: () => openPage<void>(context, const QuickMealScreen()),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 16,
                ),
                minimumSize: const Size(48, 64),
              ),
              child: const Row(
                children: [
                  Icon(Icons.restaurant_outlined),
                  SizedBox(width: 12),
                  Expanded(child: Text('開始聚餐分帳')),
                  Icon(Icons.arrow_forward),
                ],
              ),
            ),
            if (!data.hasSeenExampleResult)
              const Card(
                clipBehavior: Clip.antiAlias,
                child: _ExampleEntry(
                  title: '用範例試一次',
                  subtitle: r'兩人平分 NT$600，不會留下紀錄',
                ),
              ),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    '最近聚餐',
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () =>
                      openPage<void>(context, const QuickMealHistoryScreen()),
                  icon: const Icon(Icons.history),
                  label: const Text('全部聚餐紀錄'),
                ),
              ],
            ),
            if (data.quickMeals.isEmpty)
              const ListTile(
                leading: Icon(Icons.restaurant_menu_outlined),
                title: Text('還沒有聚餐紀錄'),
                subtitle: Text('不用建群組，也能先算這一餐。'),
              ),
            for (final meal in data.quickMeals.take(3))
              QuickMealHistoryTile(meal: meal),
          ],
        ),
        1 => PageBody(
          key: const PageStorageKey('home-groups'),
          children: [
            FilledButton.icon(
              onPressed: () => quickExpense(active),
              icon: const Icon(Icons.add),
              label: const Text('新增消費'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () =>
                  openPage<void>(context, const _GroupStatistics()),
              icon: const Icon(Icons.bar_chart_outlined),
              label: const Text('跨群組統計'),
            ),
            if (groups.isNotEmpty) _Summary(groups: groups),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('使用中'),
                  selected: !archived,
                  onSelected: (_) => setState(() => archived = false),
                ),
                ChoiceChip(
                  label: const Text('已封存'),
                  selected: archived,
                  onSelected: (_) => setState(() => archived = true),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (visible.isEmpty)
              EmptyCard(
                Icons.folder_open_outlined,
                archived ? '沒有封存的群組' : '還沒有群組',
                archived ? '已結清的群組可在群組明細封存。' : '建立群組後就能登記成員與共同消費。',
                action: archived
                    ? null
                    : OutlinedButton(
                        onPressed: () => _createGroup(context),
                        child: const Text('建立群組'),
                      ),
              ),
            for (final g in visible) _GroupCard(g),
          ],
        ),
        2 => const PersonalExpensesView(key: PageStorageKey('home-expenses')),
        _ => const _Settings(key: PageStorageKey('home-settings')),
      },
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (v) => setState(() => tab = v),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.restaurant_outlined),
            selectedIcon: Icon(Icons.restaurant),
            label: '聚餐',
          ),
          NavigationDestination(
            icon: Icon(Icons.groups_outlined),
            selectedIcon: Icon(Icons.groups),
            label: '群組',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: '我的支出',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: '設定',
          ),
        ],
      ),
    );
  }
}

class _GroupStatistics extends StatelessWidget {
  const _GroupStatistics();

  @override
  Widget build(BuildContext context) {
    final groups = _recentGroups(AppScope.of(context).data);
    return Scaffold(
      appBar: AppBar(title: const Text('跨群組統計')),
      body: PageBody(
        key: const PageStorageKey('home-statistics'),
        children: [
          const SectionTitle('各群組消費'),
          if (groups.isEmpty)
            EmptyCard(
              Icons.bar_chart,
              '尚無群組統計',
              '建立群組並記錄消費後，即可查看各分類合計。',
              action: OutlinedButton(
                onPressed: () => _createGroup(context),
                child: const Text('建立群組'),
              ),
            ),
          for (final g in groups)
            Card(
              child: ExpansionTile(
                key: PageStorageKey(g.id),
                title: Text(g.name),
                subtitle: LedgerAmount(
                  '群組總消費 · ${Money.format(g.totalExpense)}',
                ),
                children: [GroupExpenseBreakdown(g)],
              ),
            ),
        ],
      ),
    );
  }
}

class _ExampleEntry extends StatelessWidget {
  const _ExampleEntry({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Icons.school_outlined),
    title: Text(title),
    subtitle: Text(subtitle),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => openPage<void>(context, const QuickMealExampleScreen()),
  );
}

class _Summary extends StatelessWidget {
  const _Summary({required this.groups});
  final List<Ledger> groups;
  @override
  Widget build(BuildContext context) {
    final totals = BalanceService.overview(groups);
    final net = totals.net;
    final colors = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: LedgerStyle.inset,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 32,
              runSpacing: 8,
              children: [
                _Metric(
                  '總應付',
                  totals.payable,
                  balanceColor(colors, -totals.payable),
                ),
                _Metric(
                  '總應收',
                  totals.receivable,
                  balanceColor(colors, totals.receivable),
                ),
              ],
            ),
            const Divider(height: 24),
            const Text('我的淨餘額'),
            LedgerAmount.detail(
              '${net < 0
                  ? '−'
                  : net > 0
                  ? '+'
                  : ''}${Money.format(net.abs())}',
            ),
            if (totals.payable > 0 && totals.receivable > 0)
              const Text('各群組分開還款，應付和應收不會互相抵銷。'),
          ],
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric(this.label, this.amount, this.color);
  final String label;
  final int amount;
  final Color color;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Theme.of(context).textTheme.labelMedium),
      LedgerAmount(Money.format(amount), prominent: true, color: color),
    ],
  );
}

class _GroupCard extends StatelessWidget {
  const _GroupCard(this.group);
  final Ledger group;
  @override
  Widget build(BuildContext context) {
    final balances = BalanceService.balances(group);
    final value = balances[group.self.id]!;
    final colors = Theme.of(context).colorScheme;
    final status = group.archived
        ? '已封存'
        : balances.values.any((v) => v != 0)
        ? '未結清'
        : '已結清';
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: colors.primaryContainer,
          foregroundColor: colors.onPrimaryContainer,
          child: Icon(categoryIcon(group.category)),
        ),
        title: Text(
          group.name,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${group.members.where((m) => m.isActive).length} 位成員 · $status',
            ),
            LedgerAmount(
              '我：${balanceLabel(value)}',
              color: balanceColor(colors, value),
            ),
          ],
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => openPage(context, GroupScreen(groupId: group.id)),
      ),
    );
  }
}

class _Settings extends StatefulWidget {
  const _Settings({super.key});
  @override
  State<_Settings> createState() => _SettingsState();
}

class _SettingsState extends State<_Settings> {
  bool savingAppearance = false;

  Future<void> selectAppearance(AppAppearance appearance) async {
    final controller = AppScope.of(context);
    if (savingAppearance || controller.data.appearance == appearance) return;
    setState(() => savingAppearance = true);
    try {
      await controller.change((repo) => repo.setAppearance(appearance));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorMessage(error))));
      }
    } finally {
      if (mounted) setState(() => savingAppearance = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    final colors = Theme.of(context).colorScheme;
    return PageBody(
      children: [
        const SectionTitle('朋友與轉帳'),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.contacts_outlined),
                title: const Text('常用朋友'),
                subtitle: Text('${c.data.activeFriends.length} 位朋友'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => openPage<void>(context, const FriendsScreen()),
              ),
              const Divider(height: 1, indent: 56),
              ListTile(
                leading: const Icon(Icons.account_balance_outlined),
                title: Text(bankSettingsTitle),
                subtitle: Text(c.data.selectedBank?.label ?? '尚未選擇'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => openPage<void>(context, const BankAppScreen()),
              ),
            ],
          ),
        ),
        const SectionTitle('帳本與教學'),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.file_present_outlined),
                title: const Text('備份與還原'),
                subtitle: const Text('匯出帳本檔案，或從備份檔還原'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => openPage<void>(context, const BackupScreen()),
              ),
              const Divider(height: 1, indent: 56),
              const _ExampleEntry(title: '重看分帳教學', subtitle: '查看兩人平分的範例'),
            ],
          ),
        ),
        const SectionTitle('個人偏好'),
        Card(
          child: ListTile(
            leading: const Icon(Icons.person_outline),
            title: const Text('我的預設名稱'),
            subtitle: Text(c.data.defaultName),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => editName(
              context,
              title: '我的預設名稱',
              initial: c.data.defaultName,
              save: (name) => c.change((repo) => repo.setDefaultName(name)),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text('外觀', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: AppAppearance.values.map((mode) {
            final selected = c.data.appearance == mode;
            final foreground = selected
                ? colors.onPrimaryContainer
                : colors.onSurface;
            final (label, icon) = switch (mode) {
              AppAppearance.light => ('光亮模式', Icons.light_mode_outlined),
              AppAppearance.dark => ('黑暗模式', Icons.dark_mode_outlined),
            };
            return ChoiceChip(
              label: Text(label),
              selected: selected,
              backgroundColor: colors.surface,
              selectedColor: colors.primaryContainer,
              disabledColor: selected
                  ? colors.primaryContainer
                  : colors.surface,
              labelStyle: TextStyle(color: foreground),
              avatar: Icon(
                selected ? Icons.check : icon,
                size: 18,
                color: foreground,
              ),
              showCheckmark: false,
              onSelected: savingAppearance
                  ? null
                  : (_) => selectAppearance(mode),
            );
          }).toList(),
        ),
        const SectionTitle('關於帳本'),
        const Card(
          child: Padding(
            padding: EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('本機離線儲存', style: TextStyle(fontWeight: FontWeight.bold)),
                SizedBox(height: 8),
                Text('帳本儲存在這台裝置，不會自動同步或備份。解除安裝、清除 App 資料或遺失裝置時，記帳資料可能遺失。'),
                Divider(height: 28),
                _InstalledAppVersion(),
                SizedBox(height: 4),
                Text('還款建議僅供核對，實際轉帳後請手動登記。'),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _InstalledAppVersion extends StatefulWidget {
  const _InstalledAppVersion();

  @override
  State<_InstalledAppVersion> createState() => _InstalledAppVersionState();
}

class _InstalledAppVersionState extends State<_InstalledAppVersion> {
  late final _packageInfo = PackageInfo.fromPlatform();

  @override
  Widget build(BuildContext context) => FutureBuilder<PackageInfo>(
    future: _packageInfo,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Text('$appName · 正在讀取版本…');
      }
      final version = snapshot.data?.version.trim() ?? '';
      if (version.isEmpty) return const Text('$appName · 無法取得版本資訊');
      final build = snapshot.data!.buildNumber.trim();
      final suffix = build.isEmpty ? '' : '（組建 $build）';
      final preview =
          snapshot.data!.packageName == 'com.example.split_together.preview';
      const source = String.fromEnvironment('PREVIEW_SOURCE');
      final hasSource =
          preview && RegExp(r'^[a-fA-F0-9]{12}$').hasMatch(source);
      final lines = [
        '$appName · 版本 $version$suffix',
        if (preview) 'Preview 試用版',
        if (hasSource) '來源 commit · $source',
      ];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in lines) Text(line),
          if (hasSource) const Text('來源代碼用來核對程式版本，同一份程式可以建置多個 APK。'),
          TextButton.icon(
            icon: const Icon(Icons.copy_outlined),
            label: const Text('複製版本資訊'),
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              String message;
              try {
                await Clipboard.setData(ClipboardData(text: lines.join('\n')));
                message = '已複製版本資訊。';
              } catch (_) {
                message = '無法複製版本資訊，請再試一次。';
              }
              if (context.mounted) {
                messenger.showSnackBar(SnackBar(content: Text(message)));
              }
            },
          ),
        ],
      );
    },
  );
}
