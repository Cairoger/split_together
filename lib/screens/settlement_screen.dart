import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/repository.dart';
import '../domain.dart';
import '../state.dart';
import '../ui.dart';
import '../warm_ui.dart';
import 'bank_screen.dart';
import 'expense_screens.dart' show LedgerDateField;
import 'expense_visuals.dart';

class SettlementScreen extends StatefulWidget {
  const SettlementScreen({super.key, required this.groupId});
  final String groupId;

  @override
  State<SettlementScreen> createState() => _SettlementScreenState();
}

class _SettlementScreenState extends State<SettlementScreen> {
  bool _deleting = false;
  String? _lastSavedId;
  int _saveCount = 0;
  String? _error;

  String _direction(Ledger group, String from, String to) =>
      '${group.member(from).name} → ${group.member(to).name}';

  Future<void> _copy(Ledger group, List<Transfer> suggestions) async {
    final text = [
      '${group.name}｜建議還款清單',
      for (final t in suggestions)
        '${_direction(group, t.fromId, t.toId)}　${Money.format(t.amount)}',
    ].join('\n');
    final confirmed = await confirmAction(context, '預覽全組還款清單', text, '確認複製');
    if (!confirmed || !mounted) return;
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已複製還款清單')));
      }
    } catch (_) {
      if (mounted) setState(() => _error = '無法使用剪貼簿，請再試一次。');
    }
  }

  Future<void> _remove(Ledger group, Repayment payment) async {
    if (_deleting) return;
    final controller = AppScope.of(context);
    setState(() {
      _deleting = true;
      _error = null;
    });
    try {
      final direction = _direction(group, payment.fromId, payment.toId);
      if (!await confirmAction(
            context,
            '刪除這筆還款紀錄？',
            '$direction　${Money.format(payment.amount)}\n'
                '刪除後會重新計算群組餘額與轉帳建議，不會撤回已完成的銀行轉帳或現金付款。',
            '確認刪除',
          ) ||
          !mounted) {
        return;
      }
      await controller.change(
        (repo) => repo.deleteRepayment(group.id, payment.id),
      );
    } catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  Future<void> _correct(Ledger group, Repayment payment) async {
    final controller = AppScope.of(context);
    int limit;
    try {
      limit = repaymentCorrectionLimit(group, payment);
    } on FormatException {
      setState(() => _error = '依目前帳目，這筆還款沒有可更正的金額。請先核對消費與還款紀錄。');
      return;
    }
    final changed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CorrectionDialog(
        direction: _direction(group, payment.fromId, payment.toId),
        payment: payment,
        limit: limit,
        save: (amount) => controller.change(
          (repo) => repo.correctRepayment(group.id, payment, amount),
        ),
      ),
    );
    if (mounted && changed == true) {
      WarmMotion.success();
      setState(() {
        _lastSavedId = payment.id;
        _saveCount++;
        _error = null;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已更正還款金額，餘額與建議已更新。')));
    }
  }

  Future<void> _form([Transfer? suggestion]) async {
    final id = await openPage<String>(
      context,
      _RepaymentForm(groupId: widget.groupId, suggestion: suggestion),
    );
    if (mounted && id != null) {
      WarmMotion.success();
      setState(() {
        _lastSavedId = id;
        _saveCount++;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final group = AppScope.of(context).group(widget.groupId);
    final latest = latestRepayment(group);
    final details = BalanceService.breakdown(group);
    final balances = details.map((id, item) => MapEntry(id, item.net));
    String name(String id) => id == group.self.id ? '你' : group.member(id).name;
    final suggestions = SettlementService.suggest(balances);
    final mine = <Transfer>[];
    final others = <Transfer>[];
    for (final t in suggestions) {
      final involvesMe = t.fromId == group.self.id || t.toId == group.self.id;
      (involvesMe ? mine : others).add(t);
    }
    Widget suggestion(Transfer t) => _Suggestion(
      key: ValueKey((t.fromId, t.toId)),
      from: name(t.fromId),
      to: name(t.toId),
      amount: t.amount,
      payable: -balances[t.fromId]!,
      receivable: balances[t.toId]!,
      counterparty: t.fromId == group.self.id
          ? group.member(t.toId)
          : t.toId == group.self.id
          ? group.member(t.fromId)
          : null,
      onRecord: group.archived ? null : () => _form(t),
    );
    final saved = group.repayments
        .where((r) => r.id == _lastSavedId)
        .firstOrNull;
    return Scaffold(
      appBar: AppBar(title: const Text('建議怎麼轉帳')),
      body: PageBody(
        // Return to the updated suggestions even if the form opened far down the list.
        key: ValueKey(_saveCount),
        children: [
          GroupAmountPanel(
            title: '${group.name} · 我的餘額',
            amount: balances[group.self.id] == 0
                ? '個人已結清 · ${Money.format(0)}'
                : balanceLabel(balances[group.self.id]!),
            art: TablePicture.purse,
            details: [if (group.archived) const Text('已封存 · 僅供查閱')],
          ),
          if (saved != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Semantics(
                liveRegion: true,
                child: Row(
                  children: [
                    Icon(
                      Icons.check_circle,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: LedgerAmount(
                        '已記錄實付 · ${_direction(group, saved.fromId, saved.toId)} ${Money.format(saved.amount)}',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          SectionTitle(saved == null ? '還款建議' : '更新後的還款建議'),
          if (suggestions.isEmpty)
            const EmptyCard(
              Icons.check_circle_outline,
              '所有帳目已結清',
              '目前沒有需要還款的成員。',
            )
          else ...[
            Row(
              children: [
                Icon(
                  Icons.info_outline,
                  color: Theme.of(context).colorScheme.primary,
                  size: 20,
                ),
                const SizedBox(width: 8),
                const Expanded(child: Text('這是轉帳建議，還沒付款')),
              ],
            ),
            const SectionTitle('我的轉帳'),
            if (mine.isEmpty)
              const Text('你已結清，其他成員仍有款項待還。')
            else
              ...mine.map(suggestion),
            if (others.isNotEmpty) ...[
              const SectionTitle('其他成員'),
              ...others.map(suggestion),
            ],
            const SizedBox(height: 8),
            if (!group.archived)
              TextButton.icon(
                onPressed: _form,
                icon: const Icon(Icons.add),
                label: const Text('登記其他還款'),
              ),
            if (!group.archived) const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => _copy(group, suggestions),
              icon: const Icon(Icons.copy),
              label: const Text('複製還款清單'),
            ),
          ],
          const SectionTitle('成員餘額'),
          Card(
            child: Column(
              children: [
                for (final m in group.members)
                  _MemberDetails(
                    key: ValueKey(m.id),
                    member: m,
                    detail: details[m.id]!,
                  ),
              ],
            ),
          ),
          const SectionTitle('還款紀錄'),
          if (_error != null)
            Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (group.repayments.isEmpty)
            const ListTile(
              leading: Icon(Icons.receipt_long_outlined),
              title: Text('尚無還款紀錄。'),
            ),
          for (final payment in group.repayments)
            Card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ListTile(
                    title: Text(
                      _direction(group, payment.fromId, payment.toId),
                    ),
                    subtitle: Text(
                      [
                        '實付 ${Money.format(payment.amount)}　·　${shortDate(payment.paidAt)}',
                        if (payment.note.isNotEmpty) payment.note,
                      ].join('\n'),
                    ),
                  ),
                  if (!group.archived)
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: Theme.of(context).colorScheme.error,
                      ),
                      icon: const Icon(Icons.delete_outline),
                      label: Text(
                        '刪除這筆紀錄',
                        semanticsLabel:
                            '刪除這筆紀錄，${_direction(group, payment.fromId, payment.toId)}，${Money.format(payment.amount)}，${shortDate(payment.paidAt)}',
                      ),
                      onPressed: _deleting
                          ? null
                          : () => _remove(group, payment),
                    ),
                  if (!group.archived && payment.id == latest?.id)
                    TextButton.icon(
                      onPressed: _deleting
                          ? null
                          : () => _correct(group, payment),
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('更正最後一筆還款金額'),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _CorrectionDialog extends StatefulWidget {
  const _CorrectionDialog({
    required this.direction,
    required this.payment,
    required this.limit,
    required this.save,
  });

  final String direction;
  final Repayment payment;
  final int limit;
  final Future<void> Function(int amount) save;

  @override
  State<_CorrectionDialog> createState() => _CorrectionDialogState();
}

class _CorrectionDialogState extends State<_CorrectionDialog> {
  late String text = Money.input(widget.payment.amount);
  bool saving = false;
  String? error;

  Future<void> _save(int amount) async {
    if (saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.save(amount);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        saving = false;
        error = e is FormatException ? e.message : '未能更正，原紀錄已保留。請再試一次。';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    int? amount;
    String? invalid;
    try {
      amount = Money.parseTwd(text);
      if (amount > widget.limit) invalid = '金額超過可更正上限。';
    } on FormatException catch (e) {
      invalid = e.message;
    }
    return PopScope(
      canPop: !saving,
      child: AlertDialog(
        scrollable: true,
        title: const Text('更正還款金額'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('${shortDate(widget.payment.paidAt)}　${widget.direction}'),
            LedgerAmount('原實付 ${Money.format(widget.payment.amount)}'),
            const Text('只修改這筆紀錄的金額，日期和備註會保留。這個操作不會轉帳。'),
            const SizedBox(height: 16),
            TextFormField(
              initialValue: text,
              readOnly: saving,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: '更正後實付',
                helperText: '上限 ${Money.format(widget.limit)}',
                helperMaxLines: 3,
                errorText: invalid,
                errorMaxLines: 4,
              ),
              onChanged: (value) => setState(() {
                text = value;
                error = null;
              }),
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
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed:
                saving ||
                    invalid != null ||
                    amount == null ||
                    amount == widget.payment.amount
                ? null
                : () => _save(amount!),
            child: Text(saving ? '儲存中…' : '確認更正'),
          ),
        ],
      ),
    );
  }
}

class _Suggestion extends StatelessWidget {
  const _Suggestion({
    super.key,
    required this.from,
    required this.to,
    required this.amount,
    required this.payable,
    required this.receivable,
    required this.counterparty,
    required this.onRecord,
  });

  final String from, to;
  final int amount, payable, receivable;
  final Member? counterparty;
  final VoidCallback? onRecord;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            label: '$from應付給$to ${Money.format(amount)}',
            excludeSemantics: true,
            child: Row(
              children: [
                if (counterparty != null &&
                    MediaQuery.textScalerOf(context).scale(16) <= 21) ...[
                  MemberPortrait(counterparty!, size: 36),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: LedgerAmount('$from → $to｜${Money.format(amount)}'),
                ),
              ],
            ),
          ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text('為什麼這樣轉？', semanticsLabel: '為什麼建議$from轉給$to？'),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            childrenPadding: const EdgeInsets.only(bottom: 12),
            children: [
              Text(
                '這個群組裡，$from共應付 ${Money.format(payable)}，$to共應收 ${Money.format(receivable)}。這筆建議由$from轉 ${Money.format(amount)} 給$to。',
              ),
              const SizedBox(height: 8),
              const Text('先算每個人最後該付或該收多少，再把要付的錢分給應收的人。收款人可能不同，但你最後付或收的總額不變。'),
              const SectionTitle('範例'),
              const Text(
                r'假設你要給小林 NT$300，小林要給小安 NT$300，你可以直接給小安 NT$300，小林就不用先收再轉。',
              ),
              const SizedBox(height: 8),
              const Text('要核對這個群組的實際款項，請展開下方「成員餘額」中的姓名。'),
            ],
          ),
          if (onRecord != null)
            FilledButton.tonal(
              onPressed: onRecord,
              child: Text(
                '登記已付款',
                semanticsLabel: '登記已付款，$from轉給$to ${Money.format(amount)}',
              ),
            ),
        ],
      ),
    ),
  );
}

class _MemberDetails extends StatelessWidget {
  const _MemberDetails({super.key, required this.member, required this.detail});
  final Member member;
  final MemberBalance detail;

  @override
  Widget build(BuildContext context) => ExpansionTile(
    leading: MemberPortrait(member),
    title: Text(member.isSelf ? '${member.name}（你）' : member.name),
    subtitle: LedgerAmount(
      balanceLabel(detail.net),
      color: balanceColor(Theme.of(context).colorScheme, detail.net),
    ),
    expandedCrossAxisAlignment: CrossAxisAlignment.start,
    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    children: [
      LedgerAmount.detail('先付金額　${Money.format(detail.advanced)}'),
      LedgerAmount.detail('自己分攤　${Money.format(detail.share)}'),
      LedgerAmount.detail('已付還款　${Money.format(detail.repaid)}'),
      LedgerAmount.detail('已收還款　${Money.format(detail.received)}'),
      const Divider(),
      LedgerAmount.detail(
        '${Money.input(detail.advanced)} − ${Money.input(detail.share)} ＋ '
        '${Money.input(detail.repaid)} − ${Money.input(detail.received)} '
        '＝ ${Money.input(detail.net)}（元）',
      ),
    ],
  );
}

class _RepaymentForm extends StatefulWidget {
  const _RepaymentForm({required this.groupId, this.suggestion});
  final String groupId;
  final Transfer? suggestion;

  @override
  State<_RepaymentForm> createState() => _RepaymentFormState();
}

class _RepaymentFormState extends State<_RepaymentForm> {
  final _amount = TextEditingController();
  final _id = newId();
  String? _from, _to, _error;
  var _note = '';
  var _date = DateTime.now();
  bool _initialized = false;
  bool _busy = false;

  int _limit(Map<String, int> balances) => math.min(
    Money.maxMinor,
    math.min(-(balances[_from] ?? 0), balances[_to] ?? 0),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final balances = BalanceService.balances(
      AppScope.of(context).group(widget.groupId),
    );
    final suggestion =
        widget.suggestion ?? SettlementService.suggest(balances).firstOrNull;
    _from = suggestion?.fromId;
    _to = suggestion?.toId;
    if (suggestion != null) {
      _amount.text = Money.input(math.min(suggestion.amount, Money.maxMinor));
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  String _remaining(Ledger group, String from, int balance, int amount) =>
      '記錄後，${group.member(from).name}在群組仍應付 ${Money.format(-balance - amount)}';

  Future<void> _submit(Ledger group) async {
    if (_busy) return;
    final controller = AppScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      validateNewRepaymentDate(_date, DateTime.now());
      final from = _from!, to = _to!, amount = Money.parse(_amount.text);
      final direction = '${group.member(from).name} → ${group.member(to).name}';
      final ok = await confirmAction(
        context,
        '確認已還款',
        '${shortDate(_date)}　$direction\n'
            '這次實付 ${Money.format(amount)}\n'
            '${_remaining(group, from, BalanceService.balances(group)[from]!, amount)}\n\n'
            '確認已付款再記錄。儲存後會重新計算全組建議，剩餘款項可能要付給不同的人。',
        '確認記錄',
      );
      if (!ok || !mounted) return;
      final payment = Repayment(
        id: _id,
        fromId: from,
        toId: to,
        amount: amount,
        paidAt: _date.toUtc(),
        note: _note.trim(),
        createdAt: DateTime.now().toUtc(),
      );
      await controller.change((repo) => repo.addRepayment(group.id, payment));
      if (mounted) Navigator.pop(context, payment.id);
    } catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final group = AppScope.of(context).group(widget.groupId);
    final balances = BalanceService.balances(group);
    final debtors = group.members.where((m) => balances[m.id]! < 0);
    final creditors = group.members.where((m) => balances[m.id]! > 0);
    final limit = _limit(balances);
    String? invalid;
    int? value;
    try {
      value = Money.parse(_amount.text);
      if (value > limit) invalid = '還款金額超過可記錄上限。';
    } catch (e) {
      invalid = _amount.text.isEmpty ? '請輸入還款金額。' : errorMessage(e);
    }
    final from = debtors.any((m) => m.id == _from) ? _from : null;
    final to = creditors.any((m) => m.id == _to) ? _to : null;
    return Scaffold(
      appBar: AppBar(title: const Text('記錄還款')),
      body: PageBody(
        children: [
          if (group.archived)
            const EmptyCard(Icons.inventory_2_outlined, '群組已封存', '解除封存後即可記錄還款。')
          else if (debtors.isEmpty)
            const EmptyCard(
              Icons.check_circle_outline,
              '所有帳目已結清',
              '目前沒有需要還款的成員。',
            )
          else ...[
            DropdownButtonFormField<String>(
              initialValue: from,
              isDense: false,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: '付款人',
                prefixIcon: from == null
                    ? null
                    : Padding(
                        padding: const EdgeInsets.all(8),
                        child: MemberPortrait(group.member(from), size: 32),
                      ),
              ),
              items: [
                for (final m in debtors)
                  DropdownMenuItem(value: m.id, child: Text(m.name)),
              ],
              onChanged: _busy
                  ? null
                  : (value) => setState(() {
                      if (value != _from) WarmMotion.select();
                      _from = value;
                      _amount.text = Money.input(_limit(balances));
                    }),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: to,
              isDense: false,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: '收款人',
                prefixIcon: to == null
                    ? null
                    : Padding(
                        padding: const EdgeInsets.all(8),
                        child: MemberPortrait(group.member(to), size: 32),
                      ),
              ),
              items: [
                for (final m in creditors)
                  DropdownMenuItem(value: m.id, child: Text(m.name)),
              ],
              onChanged: _busy
                  ? null
                  : (value) => setState(() {
                      if (value != _to) WarmMotion.select();
                      _to = value;
                      _amount.text = Money.input(_limit(balances));
                    }),
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const ValueKey('repayment-amount'),
              controller: _amount,
              readOnly: _busy,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                labelText: '還款金額',
                prefixText: 'NT\$ ',
                helperText: '本次最多可記錄 ${Money.format(math.max(0, limit))}',
                helperMaxLines: 2,
                errorText: invalid,
                errorMaxLines: 2,
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() {}),
            ),
            if (from != null && value != null && invalid == null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: WarmPanel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      LedgerAmount('這次實付 ${Money.format(value)}'),
                      const SizedBox(height: 4),
                      LedgerAmount.detail(
                        _remaining(group, from, balances[from]!, value),
                      ),
                      const SizedBox(height: 4),
                      const Text('剩餘款項依更新後的還款建議分配。'),
                    ],
                  ),
                ),
              ),
            if (from == group.self.id && to != null)
              RecipientBankCard(
                key: ValueKey(to),
                member: group.member(to),
                amount: invalid == null ? value : null,
              ),
            const SizedBox(height: 12),
            LedgerDateField(
              label: '實際付款日',
              throughToday: true,
              date: _date,
              onChanged: _busy ? null : (v) => setState(() => _date = v),
            ),
            const SizedBox(height: 12),
            TextFormField(
              readOnly: _busy,
              initialValue: _note,
              maxLines: 3,
              minLines: 1,
              decoration: const InputDecoration(labelText: '備註（選填）'),
              onChanged: (v) => _note = v,
            ),
            const SizedBox(height: 20),
            if (_error != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            FilledButton(
              onPressed: _busy || invalid != null || from == null || to == null
                  ? null
                  : () => _submit(group),
              child: Text(_busy ? '處理中…' : '儲存還款'),
            ),
          ],
        ],
      ),
    );
  }
}
