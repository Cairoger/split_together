import 'package:material_ui/material_ui.dart';

import '../data/repository.dart';
import '../domain.dart';
import '../state.dart';
import '../ui.dart';
import '../warm_ui.dart';
import 'expense_additions.dart';
import 'expense_split_controls.dart';
import 'expense_visuals.dart';

const _methods = {
  SplitMethod.equal: '平分',
  SplitMethod.exact: '指定金額',
  SplitMethod.percent: '百分比',
  SplitMethod.weight: '按份數分',
};

class LedgerDateField extends StatelessWidget {
  const LedgerDateField({
    super.key,
    required this.label,
    required this.date,
    required this.onChanged,
    this.throughToday = false,
  });

  final String label;
  final bool throughToday;
  final DateTime date;
  final ValueChanged<DateTime>? onChanged;

  @override
  Widget build(BuildContext context) {
    final local = date.toLocal();
    final changed = onChanged;
    return OutlinedButton.icon(
      icon: const Icon(Icons.calendar_today_outlined),
      label: Text('$label　${shortDate(local)}'),
      onPressed: changed == null
          ? null
          : () async {
              final lastDate = throughToday
                  ? DateTime.now()
                  : DateTime(local.year > 2100 ? local.year : 2100, 12, 31);
              final picked = await showDatePicker(
                context: context,
                initialDate: local.isAfter(lastDate) ? lastDate : local,
                firstDate: DateTime(local.year < 1900 ? local.year : 1900),
                lastDate: lastDate,
                helpText: '選擇$label',
                cancelText: '取消',
                confirmText: '確定',
              );
              if (picked != null && context.mounted) {
                changed(
                  DateTime(
                    picked.year,
                    picked.month,
                    picked.day,
                    local.hour,
                    local.minute,
                    local.second,
                  ),
                );
              }
            },
    );
  }
}

class ExpenseFormScreen extends StatefulWidget {
  const ExpenseFormScreen({super.key, required this.groupId, this.expenseId});

  final String groupId;
  final String? expenseId;

  @override
  State<ExpenseFormScreen> createState() => _ExpenseFormScreenState();
}

class _ExpenseFormScreenState extends State<ExpenseFormScreen> {
  static const _categories = ['餐飲', '交通', '住宿', '購物', '娛樂', '其他'];
  final _exactAmounts = <String, TextEditingController>{};
  final _percentages = <String, int>{};
  final _portions = <String, int>{};
  final _additions = <String, String>{};
  final _selected = <String>{};
  late final String _id;
  late final DateTime _createdAt;
  Expense? _original;
  late String _title, _amount, _payer, _category, _note;
  late DateTime _date;
  late SplitMethod _method;
  bool _initialized = false;
  bool _busy = false;
  bool _moreExpanded = false;
  bool _methodsExpanded = false;
  String? _error;

  @override
  void dispose() {
    for (final field in _exactAmounts.values) {
      field.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final group = AppScope.of(context).group(widget.groupId);
    final old = group.expenses
        .where((e) => e.id == widget.expenseId)
        .firstOrNull;
    _original = old;
    _id = old?.id ?? newId();
    _createdAt = old?.createdAt ?? DateTime.now().toUtc();
    _title = old?.title ?? '';
    _amount = old == null ? '' : Money.input(old.amount);
    _payer = old?.payerId ?? group.self.id;
    _category = old?.category ?? _categories.first;
    _note = old?.note ?? '';
    _date = old?.spentAt.toLocal() ?? DateTime.now();
    _method = old?.method ?? SplitMethod.equal;
    _methodsExpanded = _method != SplitMethod.equal;
    _selected.addAll(
      old?.shares.keys ??
          group.members.where((m) => m.isActive).map((m) => m.id),
    );
    if (old != null) {
      switch (old.method) {
        case SplitMethod.exact:
          _exactAmounts.addAll(
            old.shares.map(
              (id, n) =>
                  MapEntry(id, TextEditingController(text: Money.input(n))),
            ),
          );
        case SplitMethod.percent:
          _percentages.addAll(old.inputs);
        case SplitMethod.weight:
          _portions.addAll(old.inputs);
        case SplitMethod.equal:
          _additions.addAll(
            old.inputs.map((id, n) => MapEntry(id, Money.input(n))),
          );
      }
    }
  }

  // 百分比以基點儲存。分配剩餘基點時，沿用平分對成員 ID 的尾差順序。
  void _distributePercent(int points, List<String> ids) {
    if (ids.isEmpty) return;
    _percentages.addAll(
      points == 0
          ? {for (final id in ids) id: 0}
          : SplitService.divide(points, SplitMethod.equal, ids, const {}),
    );
  }

  void _startPercentDraft() {
    if (_method == SplitMethod.percent && _percentages.isEmpty) {
      _distributePercent(10000, _selected.toList());
    }
  }

  void _changeValue(String id, int value) {
    setState(() {
      if (_method == SplitMethod.weight) {
        _portions[id] = value;
      } else if (_method == SplitMethod.percent) {
        _percentages[id] = value;
        if (_selected.length == 2) {
          final other = _selected.firstWhere((memberId) => memberId != id);
          _percentages[other] = 10000 - value;
        }
      }
    });
  }

  void _splitRemainder(String keepId) {
    WarmMotion.select();
    setState(
      () => _distributePercent(
        10000 - (_percentages[keepId] ?? 0),
        _selected.where((id) => id != keepId).toList(),
      ),
    );
  }

  Future<void> _save(
    int amount,
    Map<String, int> inputs,
    Map<String, int> shares,
  ) async {
    if (_busy) return;
    final controller = AppScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final expense = Expense(
        id: _id,
        title: _title.trim(),
        amount: amount,
        payerId: _payer,
        method: _method,
        category: _category,
        spentAt: _date.toUtc(),
        note: _note.trim(),
        createdAt: _createdAt,
        updatedAt: DateTime.now().toUtc(),
        shares: shares,
        inputs: inputs,
      );
      await controller.change(
        (repo) => repo.saveExpense(widget.groupId, expense),
      );
      if (mounted) {
        WarmMotion.success();
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = errorMessage(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final group = AppScope.of(context).group(widget.groupId);
    final editing = widget.expenseId != null;
    final heading = editing ? '編輯消費' : '新增消費';
    if (group.archived || (editing && _original == null)) {
      return Scaffold(
        appBar: AppBar(title: Text(heading)),
        body: PageBody(
          children: [
            EmptyCard(
              group.archived
                  ? Icons.inventory_2_outlined
                  : Icons.receipt_long_outlined,
              group.archived ? '群組已封存' : '找不到這筆消費',
              group.archived ? '解除封存後即可編輯消費。' : '請返回群組查看最新的消費明細。',
            ),
          ],
        ),
      );
    }
    final members = group.members.where(
      (m) => m.isActive || (_original?.shares.containsKey(m.id) ?? false),
    );
    final payers = group.members.where(
      (m) => m.isActive || _original?.payerId == m.id,
    );
    final categories = {..._categories, _category};
    final participants = members
        .where((m) => _selected.contains(m.id))
        .toList();
    final values = switch (_method) {
      SplitMethod.weight => {
        for (final id in _selected) id: _portions[id] ?? 1,
      },
      SplitMethod.percent => {
        for (final id in _selected) id: _percentages[id] ?? 0,
      },
      _ => const <String, int>{},
    };
    final exact = _method == SplitMethod.exact
        ? ExactAmounts(participants, _exactAmounts)
        : null;
    Map<String, int> inputs = values;
    int? amount;
    Map<String, int>? shares;
    String? previewError;
    try {
      amount = Money.parse(_amount);
      if (_method == SplitMethod.equal) {
        inputs = ExpenseAdditions.amounts(participants, _additions);
      }
      if (exact != null) inputs = exact.amounts;
      // 指定金額和百分比各自提示差額。未選人時仍交給原驗證提示選人。
      final complete = switch (_method) {
        SplitMethod.exact => exact!.isComplete(amount),
        SplitMethod.percent => values.values.fold(0, (a, b) => a + b) == 10000,
        _ => true,
      };
      if (_selected.isEmpty || complete) {
        shares = SplitService.divideExpense(
          amount,
          _method,
          _selected.toList(),
          inputs,
        );
      }
    } on FormatException catch (e) {
      previewError = _amount.trim().isEmpty ? '請輸入消費金額。' : errorMessage(e);
    }
    // 只有每個人的實際分攤完全相同，才能用一個金額取代逐人明細。
    final equalAmounts = _method == SplitMethod.equal
        ? shares?.values.toSet()
        : null;
    final commonShare = equalAmounts != null && equalAmounts.length == 1
        ? equalAmounts.single
        : null;
    return Scaffold(
      appBar: AppBar(title: Text(heading)),
      body: AbsorbPointer(
        absorbing: _busy,
        child: PageBody(
          children: [
            if (editing && group.repayments.isNotEmpty)
              const Text('群組已有還款紀錄。修改消費會重新計算餘額與還款建議。'),
            TextFormField(
              key: const ValueKey('expense-title'),
              initialValue: _title,
              decoration: const InputDecoration(
                labelText: '項目名稱',
                prefixIcon: Icon(Icons.receipt_long_outlined),
              ),
              textInputAction: TextInputAction.next,
              onChanged: (v) => setState(() => _title = v),
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const ValueKey('expense-amount'),
              initialValue: _amount,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
              decoration: InputDecoration(
                labelText: '消費金額',
                prefixText: r'NT$ ',
                errorText: _amount.trim().isNotEmpty && amount == null
                    ? previewError
                    : null,
                errorMaxLines: 3,
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              textInputAction: TextInputAction.done,
              onChanged: (v) => setState(() => _amount = v),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: const ValueKey('expense-payer'),
              initialValue: _payer,
              isExpanded: true,
              isDense: false,
              decoration: InputDecoration(
                labelText: '誰先付',
                prefixIcon: Padding(
                  padding: const EdgeInsets.all(8),
                  child: MemberPortrait(group.member(_payer), size: 32),
                ),
              ),
              items: [
                for (final m in payers)
                  DropdownMenuItem(value: m.id, child: Text(m.name)),
              ],
              onChanged: (v) {
                if (v == null || v == _payer) return;
                WarmMotion.select();
                setState(() => _payer = v);
              },
            ),
            const SectionTitle('誰要分攤'),
            if (!editing && _method == SplitMethod.equal)
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('已選 ${participants.length} 人'),
                  TextButton(
                    onPressed: participants.isEmpty
                        ? null
                        : () {
                            WarmMotion.select();
                            FocusManager.instance.primaryFocus?.unfocus();
                            setState(_selected.clear);
                          },
                    child: const Text('清空'),
                  ),
                  TextButton(
                    onPressed: participants.length == members.length
                        ? null
                        : () {
                            WarmMotion.select();
                            FocusManager.instance.primaryFocus?.unfocus();
                            setState(() {
                              _selected
                                ..clear()
                                ..addAll(members.map((m) => m.id));
                            });
                          },
                    child: const Text('全選啟用成員'),
                  ),
                ],
              ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final m in members)
                  FilterChip(
                    key: ValueKey('expense-member-${m.id}'),
                    // 讓姓名換行時的量測包含勾選圖示，避免第二次排版才縮窄而裁切。
                    showCheckmark: false,
                    padding: EdgeInsets.zero,
                    labelPadding: EdgeInsets.zero,
                    label: Builder(
                      builder: (context) => DefaultTextStyle(
                        style: DefaultTextStyle.of(context).style,
                        child: Container(
                          constraints: const BoxConstraints(minWidth: 48),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              MemberPortrait(m, size: 26),
                              const SizedBox(width: 6),
                              Flexible(child: Text(m.name)),
                              const SizedBox(width: 4),
                              ChoiceMark(
                                selected: _selected.contains(m.id),
                                icon: Icons.add_circle_outline,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    selected: _selected.contains(m.id),
                    onSelected: (selected) {
                      WarmMotion.select();
                      FocusManager.instance.primaryFocus?.unfocus();
                      setState(() {
                        if (selected) {
                          _selected.add(m.id);
                        } else {
                          _selected.remove(m.id);
                        }
                        _startPercentDraft();
                      });
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            WarmPanel(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          '${_methods[_method]} · ${participants.length} 人',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      if (commonShare != null)
                        LedgerAmount('每人 ${Money.format(commonShare)}'),
                    ],
                  ),
                  TextButton.icon(
                    key: const ValueKey('expense-method-toggle'),
                    onPressed: () {
                      WarmMotion.select();
                      FocusManager.instance.primaryFocus?.unfocus();
                      setState(() => _methodsExpanded = !_methodsExpanded);
                    },
                    icon: AnimatedRotation(
                      turns: _methodsExpanded ? .5 : 0,
                      duration: WarmMotion.reduced(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      child: const Icon(Icons.expand_more),
                    ),
                    label: Text(_methodsExpanded ? '收起選項' : '變更方式'),
                  ),
                ],
              ),
            ),
            AnimatedSize(
              duration: WarmMotion.reduced(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              alignment: Alignment.topLeft,
              curve: Curves.easeOutCubic,
              child: !_methodsExpanded
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          for (final entry in _methods.entries)
                            ChoiceChip(
                              key: ValueKey('expense-method-${entry.key.name}'),
                              label: Text(entry.value),
                              showCheckmark: false,
                              avatar: ChoiceMark(
                                selected: _method == entry.key,
                                icon: switch (entry.key) {
                                  SplitMethod.equal => Icons.balance,
                                  SplitMethod.exact => Icons.payments_outlined,
                                  SplitMethod.percent => Icons.percent,
                                  SplitMethod.weight => Icons.pie_chart_outline,
                                },
                              ),
                              selected: _method == entry.key,
                              onSelected: (_) {
                                FocusManager.instance.primaryFocus?.unfocus();
                                if (entry.key == _method) return;
                                WarmMotion.select();
                                setState(() {
                                  _method = entry.key;
                                  _startPercentDraft();
                                });
                              },
                            ),
                        ],
                      ),
                    ),
            ),
            WarmReveal(
              token: _method,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_method == SplitMethod.equal)
                    ExpenseAdditions(
                      members: participants,
                      drafts: _additions,
                      shared: shares == null
                          ? null
                          : amount! -
                                inputs.values.fold<int>(0, (sum, n) => sum + n),
                      onChange: (id, text) => setState(() {
                        if (text == null) {
                          _additions.remove(id);
                        } else {
                          _additions[id] = text;
                        }
                      }),
                    ),
                  if (_method != SplitMethod.equal ||
                      (shares != null && commonShare == null))
                    ExpenseSplitControls(
                      key: ValueKey(_method),
                      method: _method,
                      members: participants,
                      amount: amount,
                      shares: shares,
                      values: values,
                      exact: exact,
                      onValueChanged: _changeValue,
                      onResetPortions: () {
                        WarmMotion.select();
                        setState(() {
                          for (final id in _selected) {
                            _portions[id] = 1;
                          }
                        });
                      },
                      onExactChanged: () => setState(() {}),
                      onSplitRemainder: _splitRemainder,
                    ),
                ],
              ),
            ),
            if (previewError != null &&
                (amount != null || _amount.trim().isEmpty))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    previewError,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ExpansionTile(
              key: const ValueKey('expense-more'),
              initiallyExpanded: _moreExpanded,
              onExpansionChanged: (expanded) =>
                  setState(() => _moreExpanded = expanded),
              title: const Text('更多資料'),
              subtitle: _moreExpanded
                  ? null
                  : Text(
                      '${shortDate(_date)} · $_category · ${_note.trim().isEmpty ? '無備註' : '有備註'}',
                    ),
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 12),
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LedgerDateField(
                  label: '消費日期',
                  date: _date,
                  onChanged: (v) => setState(() => _date = v),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _category,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '分類'),
                  items: [
                    for (final category in categories)
                      DropdownMenuItem(value: category, child: Text(category)),
                  ],
                  onChanged: (v) => setState(() => _category = v!),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  initialValue: _note,
                  maxLines: 2,
                  minLines: 1,
                  decoration: const InputDecoration(labelText: '備註（選填）'),
                  onChanged: (v) => _note = v,
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_error != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (shares != null && _title.trim().isEmpty) const Text('請填寫項目名稱。'),
            FilledButton(
              key: const ValueKey('expense-save'),
              onPressed:
                  _busy ||
                      amount == null ||
                      shares == null ||
                      _title.trim().isEmpty
                  ? null
                  : () => _save(amount!, inputs, shares!),
              child: Text(_busy ? '儲存中…' : '儲存消費'),
            ),
          ],
        ),
      ),
    );
  }
}

class ExpenseDetailScreen extends StatefulWidget {
  const ExpenseDetailScreen({
    super.key,
    required this.groupId,
    required this.expenseId,
  });
  final String groupId, expenseId;

  @override
  State<ExpenseDetailScreen> createState() => _ExpenseDetailScreenState();
}

class _ExpenseDetailScreenState extends State<ExpenseDetailScreen> {
  bool _busy = false;
  String? _error;

  Future<void> _delete(Ledger group, Expense expense) async {
    if (_busy) return;
    final controller = AppScope.of(context);
    setState(() => _busy = true);
    try {
      final before = BalanceService.balances(group);
      final after = BalanceService.balances(withoutExpense(group, expense.id));
      String status(int n) =>
          n == 0 ? '已結清' : '${n > 0 ? '應收' : '應付'} ${Money.format(n.abs())}';
      final changes = [
        for (final m in group.members)
          if (before[m.id] != after[m.id])
            '${m.isSelf ? '你' : m.name}　${status(before[m.id]!)} → ${status(after[m.id]!)}',
      ];
      final message = [
        '確定刪除「${expense.title}」及這筆分攤？',
        '既有還款紀錄會保留。以下是刪除前後的帳面餘額，不會實際退款或轉帳。',
        if (changes.isEmpty) '所有人的餘額都不變。' else ...changes,
      ].join('\n\n');
      if (!await confirmAction(context, '刪除消費', message, '刪除') || !mounted) {
        return;
      }
      await controller.change(
        (repo) => repo.deleteExpense(group.id, expense.id),
      );
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final group = AppScope.of(context).group(widget.groupId);
    final expense = group.expenses
        .where((e) => e.id == widget.expenseId)
        .firstOrNull;
    return Scaffold(
      appBar: AppBar(title: const Text('消費明細')),
      body: expense == null
          ? const PageBody(
              children: [
                EmptyCard(
                  Icons.receipt_long_outlined,
                  '找不到這筆消費',
                  '請返回群組查看最新的消費明細。',
                ),
              ],
            )
          : PageBody(
              children: [
                GroupAmountPanel(
                  title: expense.title,
                  amount: Money.format(expense.amount),
                  art: expense.category == '餐飲'
                      ? TablePicture.ramen
                      : TablePicture.coins,
                  details: [
                    Text(
                      '${shortDate(expense.spentAt.toLocal())} · ${expense.category}',
                    ),
                    Text('付款人　${group.member(expense.payerId).name}'),
                  ],
                ),
                if (expense.note.isNotEmpty)
                  ListTile(
                    title: const Text('備註'),
                    subtitle: Text(expense.note),
                  ),
                SectionTitle('分攤明細 · ${_methods[expense.method]}'),
                Card(
                  child: Column(
                    children: [
                      for (final m in group.members.where(
                        (m) => expense.shares.containsKey(m.id),
                      ))
                        ListTile(
                          leading: MemberPortrait(m),
                          title: Text(m.name),
                          subtitle: LedgerAmount(
                            expense.method == SplitMethod.equal &&
                                    expense.inputs.containsKey(m.id)
                                ? '${Money.format(expense.shares[m.id]!)}（含個人加點 ${Money.format(expense.inputs[m.id]!)}）'
                                : Money.format(expense.shares[m.id]!),
                          ),
                        ),
                    ],
                  ),
                ),
                if (_error != null)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                if (!group.archived) ...[
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _busy
                        ? null
                        : () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => ExpenseFormScreen(
                                groupId: group.id,
                                expenseId: expense.id,
                              ),
                            ),
                          ),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('編輯消費'),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.error,
                    ),
                    onPressed: _busy ? null : () => _delete(group, expense),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('刪除消費'),
                  ),
                ],
              ],
            ),
    );
  }
}
