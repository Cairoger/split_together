import 'package:material_ui/material_ui.dart';

import '../domain.dart';
import '../state.dart';
import '../ui.dart';
import '../warm_ui.dart';
import 'expense_screens.dart';
import 'expense_visuals.dart';
import 'friends_screen.dart';
import 'settlement_screen.dart';

class GroupFormScreen extends StatefulWidget {
  const GroupFormScreen({super.key, this.groupId});
  final String? groupId;
  @override
  State<GroupFormScreen> createState() => _GroupFormScreenState();
}

class _GroupFormScreenState extends State<GroupFormScreen> {
  final name = TextEditingController();
  final others = TextEditingController();
  final members = <MemberDraft>[];
  String category = groupCategories.first;
  String? error;
  bool initialized = false, busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (initialized) return;
    initialized = true;
    final id = widget.groupId;
    if (id != null) {
      final group = AppScope.of(context).group(id);
      name.text = group.name;
      category = group.category;
    }
  }

  @override
  void dispose() {
    name.dispose();
    others.dispose();
    super.dispose();
  }

  Set<String> get usedNames => {
    AppScope.of(context).data.defaultName,
    for (final member in members) member.name,
  };

  List<String> get typedNames => others.text
      .split(RegExp(r'[\r\n]+'))
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();

  String? typedError(List<String> names) {
    final taken = usedNames;
    for (final value in names) {
      if (!taken.add(value)) return '群組裡已經有「$value」';
    }
    return null;
  }

  void collectNames() {
    final names = typedNames;
    if (typedError(names) != null) return;
    setState(() {
      members.addAll(names.map((n) => MemberDraft(name: n)));
      others.clear();
    });
  }

  Future<void> pickMember() async {
    if (typedError(typedNames) != null) return;
    collectNames();
    await showMemberSheet(
      context,
      usedNames: usedNames,
      usedFriendIds: members.map((m) => m.friendId).whereType<String>().toSet(),
      save: (draft) async => setState(() => members.add(draft)),
    );
  }

  Future<void> save() async {
    if (busy) return;
    final c = AppScope.of(context);
    if (name.text.trim().isEmpty) {
      setState(() => error = '請輸入群組名稱');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      var id = widget.groupId;
      if (id == null) {
        final names = typedNames;
        final issue = typedError(names);
        if (issue != null) throw FormatException(issue);
        id = await c.change(
          (r) => r.createGroupWithMembers(name.text, category, [
            ...members,
            for (final item in names) MemberDraft(name: item),
          ]),
        );
      } else {
        final existingId = id;
        await c.change((r) => r.editGroup(existingId, name.text, category));
      }
      if (mounted) {
        WarmMotion.success();
        Navigator.pop(context, id);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = errorMessage(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final creating = widget.groupId == null;
    return Scaffold(
      appBar: AppBar(title: Text(creating ? '建立群組' : '編輯群組')),
      body: PageBody(
        children: [
          TextField(
            controller: name,
            decoration: const InputDecoration(
              labelText: '群組名稱',
              hintText: '例如：台南小旅行',
              errorMaxLines: 3,
            ),
            textInputAction: TextInputAction.next,
          ),
          const SectionTitle('群組類型'),
          Wrap(
            spacing: 8,
            children: [
              for (final option in groupCategories)
                ChoiceChip(
                  showCheckmark: false,
                  avatar: ChoiceMark(
                    selected: category == option,
                    icon: categoryIcon(option),
                  ),
                  label: Text(option),
                  selected: category == option,
                  onSelected: (_) {
                    if (category == option) return;
                    WarmMotion.select();
                    setState(() => category = option);
                  },
                ),
            ],
          ),
          if (creating) ...[
            const SectionTitle('成員'),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const TableAvatar(id: quickMealSelfId, size: 40),
              title: Text(AppScope.of(context).data.defaultName),
              subtitle: const Text('我 · 自動加入'),
            ),
            const SizedBox(height: 8),
            if (members.isNotEmpty)
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final m in members)
                    InputChip(
                      label: Text(m.name),
                      avatar: m.friendId == null && !m.saveAsFriend
                          ? null
                          : const Icon(Icons.contacts_outlined, size: 16),
                      deleteButtonTooltipMessage: '移除${m.name}',
                      onDeleted: busy
                          ? null
                          : () => setState(() => members.remove(m)),
                    ),
                ],
              ),
            if (members.isNotEmpty) const SizedBox(height: 8),
            TextField(
              controller: others,
              enabled: !busy,
              minLines: 1,
              maxLines: 4,
              onChanged: (value) {
                if (value.contains('\n') && typedError(typedNames) == null) {
                  collectNames();
                } else {
                  setState(() {});
                }
              },
              decoration: InputDecoration(
                labelText: '其他成員（選填）',
                helperText: '可一次貼上多行姓名，每行一位。',
                helperMaxLines: 3,
                errorMaxLines: 3,
                errorText: typedError(typedNames),
              ),
            ),
            Wrap(
              spacing: 8,
              children: [
                TextButton.icon(
                  icon: const Icon(Icons.add),
                  onPressed:
                      busy ||
                          typedNames.isEmpty ||
                          typedError(typedNames) != null
                      ? null
                      : collectNames,
                  label: const Text('加入名單'),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.contacts_outlined),
                  onPressed: busy || typedError(typedNames) != null
                      ? null
                      : pickMember,
                  label: const Text('新增或選取朋友'),
                ),
              ],
            ),
          ],
          if (error != null)
            Semantics(
              liveRegion: true,
              child: Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: busy || (creating && typedError(typedNames) != null)
                ? null
                : save,
            child: Text(creating ? '儲存群組' : '儲存變更'),
          ),
        ],
      ),
    );
  }
}

IconData _expenseIcon(String category) => switch (category) {
  '交通' => Icons.directions_bus_outlined,
  '住宿' => Icons.hotel_outlined,
  '購物' => Icons.shopping_bag_outlined,
  '娛樂' => Icons.local_activity_outlined,
  '餐飲' => Icons.restaurant_outlined,
  _ => Icons.receipt_long_outlined,
};

class GroupExpenseBreakdown extends StatelessWidget {
  const GroupExpenseBreakdown(this.group, {super.key});

  final Ledger group;

  static String _percentage(double ratio) {
    if (ratio > 0 && ratio < 0.0001) return '小於 0.01%';
    if (ratio < 1 && ratio > 0.9999) return '大於 99.99%';
    final value = (ratio * 100).toStringAsFixed(2);
    return '${value.replaceFirst(RegExp(r'\.?0+$'), '')}%';
  }

  @override
  Widget build(BuildContext context) {
    final total = group.totalExpense;
    if (total == 0) return const ListTile(title: Text('尚無消費紀錄'));
    final categories = group.expenseByCategory.entries.toList()
      ..sort((a, b) {
        final byAmount = b.value.compareTo(a.value);
        return byAmount != 0 ? byAmount : a.key.compareTo(b.key);
      });
    final colors = Theme.of(context).colorScheme;
    return Column(
      children: [
        for (final (i, category) in categories.indexed)
          _categoryBar(category, total, colors, primary: i == 0),
      ],
    );
  }

  Widget _categoryBar(
    MapEntry<String, int> category,
    int total,
    ColorScheme colors, {
    required bool primary,
  }) {
    final ratio = category.value / total;
    final amount = Money.format(category.value);
    final percentage = _percentage(ratio);
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: '${category.key}，$amount，佔$percentage',
      child: ListTile(
        title: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          children: [
            Text(
              category.key,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [LedgerAmount(amount), Text(percentage)],
            ),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 4),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: ColoredBox(
              color: colors.surfaceContainerHighest,
              child: FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: ratio,
                child: Container(
                  height: 10,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    color: primary ? colors.primary : colors.tertiary,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class GroupScreen extends StatefulWidget {
  const GroupScreen({super.key, required this.groupId});
  final String groupId;

  @override
  State<GroupScreen> createState() => _GroupScreenState();
}

class _GroupScreenState extends State<GroupScreen> {
  String get groupId => widget.groupId;
  String? _category;

  void _filter(String? category) {
    if (_category == category) return;
    WarmMotion.select();
    setState(() => _category = category);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 編輯或刪掉該分類最後一筆消費後，回到全部分類。
    if (_category != null &&
        !AppScope.of(context)
            .group(groupId)
            .expenses
            .any((e) => e.category == _category)) {
      _category = null;
    }
  }

  Future<void> archive(BuildContext context, Ledger g) async {
    final c = AppScope.of(context);
    final action = g.archived ? '解除封存' : '封存';
    if (!await confirmAction(
      context,
      '$action群組',
      g.archived ? '解除封存後，可繼續記帳及管理成員。' : '封存後仍可查閱所有紀錄。可到「群組 → 已封存」找回並解除封存。',
      action,
    )) {
      return;
    }
    try {
      await c.change((r) => r.setArchived(groupId, !g.archived));
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorMessage(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = AppScope.of(context).group(groupId);
    final balances = BalanceService.balances(g);
    final value = balances[g.self.id]!;
    final settled = balances.values.every((amount) => amount == 0);
    final categories = g.expenseByCategory.keys.toList()..sort();
    final expenses = [...g.expenses]
      ..sort((a, b) => b.spentAt.compareTo(a.spentAt));
    return Scaffold(
      appBar: AppBar(
        title: Text(g.name),
        actions: [
          PopupMenuButton<String>(
            tooltip: '群組選項',
            itemBuilder: (_) => [
              if (!g.archived)
                const PopupMenuItem(value: 'edit', child: Text('編輯群組')),
              if (g.archived || settled)
                PopupMenuItem(
                  value: 'archive',
                  child: Text(g.archived ? '解除封存群組' : '封存群組'),
                ),
            ],
            onSelected: (option) {
              if (option == 'edit') {
                openPage<String>(context, GroupFormScreen(groupId: groupId));
              } else {
                archive(context, g);
              }
            },
          ),
        ],
      ),
      body: PageBody(
        children: [
          GroupAmountPanel(
            title: '${g.category}${g.archived ? ' · 已封存' : ''} · 群組總消費',
            amount: Money.format(g.totalExpense),
            art: g.category == '聚餐' ? TablePicture.hotpot : TablePicture.coins,
            details: [
              LedgerAmount(
                '我的餘額 · ${value == 0 ? Money.format(0) : balanceLabel(value)}',
                color: balanceColor(Theme.of(context).colorScheme, value),
              ),
              const SizedBox(height: 6),
              Text(settled ? '全組已結清' : '全組尚未結清，所有成員餘額歸零後才能封存。'),
              if (g.archived)
                const Text('可到「群組 → 已封存」找回這個群組，從群組選項解除封存。')
              else if (settled)
                const Text('可從右上角的群組選項手動封存。'),
            ],
          ),
          const SizedBox(height: 12),
          if (!g.archived)
            FilledButton.icon(
              onPressed: () =>
                  openPage(context, ExpenseFormScreen(groupId: groupId)),
              icon: const Icon(Icons.add),
              label: const Text('新增消費'),
            )
          else
            FilledButton.icon(
              onPressed: () =>
                  openPage(context, SettlementScreen(groupId: groupId)),
              icon: const Icon(Icons.swap_horiz),
              label: const Text('建議怎麼轉帳'),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (!g.archived)
                OutlinedButton.icon(
                  onPressed: () =>
                      openPage(context, SettlementScreen(groupId: groupId)),
                  icon: const Icon(Icons.swap_horiz),
                  label: Text(settled ? '建議怎麼轉帳' : '查看還款建議'),
                ),
              OutlinedButton.icon(
                onPressed: () =>
                    openPage(context, MembersScreen(groupId: groupId)),
                icon: const Icon(Icons.people_outline),
                label: const Text('成員管理'),
              ),
            ],
          ),
          const SectionTitle('消費明細'),
          if (expenses.isEmpty)
            EmptyCard(
              Icons.receipt_long_outlined,
              '尚無消費紀錄',
              g.archived ? '解除封存後即可新增消費。' : '點選「新增消費」記下群組的第一筆支出。',
            ),
          if (categories.length > 1)
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                ChoiceChip(
                  label: const Text('全部分類'),
                  showCheckmark: false,
                  avatar: ChoiceMark(
                    selected: _category == null,
                    icon: Icons.grid_view_rounded,
                  ),
                  selected: _category == null,
                  onSelected: (_) => _filter(null),
                ),
                for (final category in categories)
                  ChoiceChip(
                    label: Text('只看$category'),
                    showCheckmark: false,
                    avatar: ChoiceMark(
                      selected: _category == category,
                      icon: _expenseIcon(category),
                    ),
                    selected: _category == category,
                    onSelected: (selected) =>
                        _filter(selected ? category : null),
                  ),
              ],
            ),
          for (final e in expenses.where(
            (e) => _category == null || e.category == _category,
          ))
            WarmReveal(
              key: ValueKey(e.id),
              token: _category ?? '',
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 4,
                  vertical: 6,
                ),
                leading: MediaQuery.textScalerOf(context).scale(16) <= 21
                    ? e.category == '餐飲'
                          ? const TableArt(
                              TablePicture.ramen,
                              width: 44,
                              height: 40,
                            )
                          : CircleAvatar(
                              backgroundColor: Theme.of(context)
                                  .colorScheme
                                  .primaryContainer,
                              child: Icon(_expenseIcon(e.category)),
                            )
                    : null,
                title: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    Text(
                      e.title,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    LedgerAmount(Money.format(e.amount)),
                  ],
                ),
                subtitle: Text(
                  '${shortDate(e.spentAt)} · ${g.member(e.payerId).name} 支付',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => openPage(
                  context,
                  ExpenseDetailScreen(groupId: groupId, expenseId: e.id),
                ),
              ),
            ),
          if (expenses.isNotEmpty) ...[
            const SectionTitle('分類統計'),
            Card(child: GroupExpenseBreakdown(g)),
          ],
        ],
      ),
    );
  }
}

Future<void> editName(
  BuildContext context, {
  required String title,
  required String initial,
  required Future<void> Function(String) save,
  Future<bool> Function(BuildContext, String)? confirm,
  String? helperText,
  int maxLines = 1,
}) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _NameDialog(
    title: title,
    initial: initial,
    save: save,
    confirm: confirm,
    helperText: helperText,
    maxLines: maxLines,
  ),
);

class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.initial,
    required this.save,
    required this.confirm,
    required this.helperText,
    required this.maxLines,
  });
  final String title, initial;
  final Future<void> Function(String) save;
  final Future<bool> Function(BuildContext, String)? confirm;
  final String? helperText;
  final int maxLines;
  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late String value = widget.initial;
  String? error;
  bool busy = false;
  Future<void> submit() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final confirm = widget.confirm;
      if (confirm != null && !await confirm(context, value)) {
        if (mounted) setState(() => busy = false);
        return;
      }
      if (!mounted) return;
      await widget.save(value);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = errorMessage(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.title),
    content: TextFormField(
      autofocus: true,
      initialValue: widget.initial,
      readOnly: busy,
      minLines: 1,
      maxLines: widget.maxLines,
      onChanged: (v) => value = v,
      decoration: InputDecoration(
        labelText: '名稱',
        helperText: widget.helperText,
        helperMaxLines: 3,
        errorText: error,
        errorMaxLines: 4,
      ),
      onFieldSubmitted: (_) => submit(),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: busy ? null : submit, child: const Text('儲存')),
    ],
  );
}

class MembersScreen extends StatelessWidget {
  const MembersScreen({super.key, required this.groupId});
  final String groupId;
  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    final g = c.group(groupId);
    final balances = BalanceService.balances(g);
    final friends = {for (final friend in c.data.friends) friend.id: friend};
    return Scaffold(
      appBar: AppBar(title: const Text('成員管理')),
      body: PageBody(
        children: [
          if (!g.archived)
            FilledButton.icon(
              icon: const Icon(Icons.person_add_outlined),
              label: const Text('新增成員'),
              onPressed: () => showMemberSheet(
                context,
                usedNames: g.members.map((m) => m.name).toSet(),
                usedFriendIds: g.members
                    .map((m) => m.friendId)
                    .whereType<String>()
                    .toSet(),
                save: (draft) =>
                    c.change((r) => r.addGroupMember(groupId, draft)),
              ),
            ),
          SectionTitle('群組成員 · ${g.members.length} 人'),
          for (final m in g.members)
            Card(
              child: ListTile(
                title: Text(
                  '${m.name}${m.isSelf && m.name != '我' ? '（我）' : ''}${m.isActive ? '' : '（已停用）'}',
                ),
                leading: MemberPortrait(m),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LedgerAmount(
                      balanceLabel(balances[m.id]!),
                      color: balanceColor(
                        Theme.of(context).colorScheme,
                        balances[m.id]!,
                      ),
                    ),
                    if (friends[m.friendId] case final friend?)
                      Text(friendAccountSummary(friend)),
                  ],
                ),
                trailing: g.archived
                    ? null
                    : PopupMenuButton<String>(
                        tooltip: '${m.name}的成員選項',
                        itemBuilder: (_) => [
                          const PopupMenuItem(
                            value: 'rename',
                            child: Text('重新命名'),
                          ),
                          if (!m.isSelf)
                            PopupMenuItem(
                              value: 'friend',
                              child: Text(
                                m.friendId == null ? '連結常用朋友' : '朋友收款資料',
                              ),
                            ),
                          if (!m.isSelf && m.isActive)
                            PopupMenuItem(
                              value: 'deactivate',
                              enabled: balances[m.id] == 0,
                              child: Text(
                                balances[m.id] == 0 ? '停用成員' : '結清後可停用',
                              ),
                            ),
                        ],
                        onSelected: (v) async {
                          if (v == 'rename') {
                            await editName(
                              context,
                              title: '重新命名',
                              initial: m.name,
                              save: (name) => c.change(
                                (r) => r.renameMember(groupId, m.id, name),
                              ),
                            );
                          } else if (v == 'friend') {
                            final id = m.friendId;
                            if (id != null) {
                              await openPage(
                                context,
                                FriendDetailScreen(friendId: id),
                              );
                            } else {
                              await showMemberSheet(
                                context,
                                linkName: m.name,
                                usedNames: g.members
                                    .where((other) => other.id != m.id)
                                    .map((m) => m.name)
                                    .toSet(),
                                usedFriendIds: g.members
                                    .map((m) => m.friendId)
                                    .whereType<String>()
                                    .toSet(),
                                save: (draft) => c.change(
                                  (r) =>
                                      r.linkMemberFriend(groupId, m.id, draft),
                                ),
                              );
                            }
                          } else if (await confirmAction(
                            context,
                            '停用成員',
                            '保留${m.name}的歷史紀錄，新增消費時將不再預選這位成員。',
                            '停用',
                          )) {
                            try {
                              await c.change(
                                (r) => r.deactivateMember(groupId, m.id),
                              );
                            } catch (e) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(errorMessage(e))),
                                );
                              }
                            }
                          }
                        },
                      ),
              ),
            ),
        ],
      ),
    );
  }
}
