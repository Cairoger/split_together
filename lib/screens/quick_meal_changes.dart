import 'package:material_ui/material_ui.dart';

import '../domain.dart';
import '../state.dart';
import '../ui.dart';

class QuickMealChanges extends StatefulWidget {
  const QuickMealChanges({
    super.key,
    required this.original,
    required this.updated,
  });
  final QuickMeal original, updated;
  @override
  State<QuickMealChanges> createState() => _QuickMealChangesState();
}

class _QuickMealChangesState extends State<QuickMealChanges> {
  bool expanded = false;

  String _position(int balance) => balance == 0
      ? '你不用轉帳'
      : '你${balance > 0 ? '應收' : '應付'} ${Money.format(balance.abs())}';

  String _personalChange(int before, int after) {
    if (before != 0 && before.sign == after.sign) {
      return '${_position(before)} → ${Money.format(after.abs())}';
    }
    return '${_position(before)} → ${_position(after)}';
  }

  @override
  Widget build(BuildContext context) {
    final old = widget.original, next = widget.updated;
    final controller = context
        .dependOnInheritedWidgetOfExactType<AppScope>()
        ?.notifier;
    final reviewCount = controller?.data.progressFor(next).review.length ?? 0;
    final names = {...old.people, ...next.people};
    // 同名時只在預覽編號，兩側都使用同一份 ID 對照。
    final counts = <String, int>{};
    for (final name in names.values) {
      counts[name] = (counts[name] ?? 0) + 1;
    }
    final seen = <String, int>{};
    final labels = names.map((id, name) {
      final n = (seen[name] ?? 0) + 1;
      seen[name] = n;
      return MapEntry(id, counts[name] == 1 ? name : '$name（$n）');
    });
    String pair((String, String) ids) =>
        '${labels[ids.$1]} → ${labels[ids.$2]}';
    String change(String label, int a, int b) =>
        '$label ${Money.format(a)} → ${Money.format(b)}';
    Iterable<String> cash(
      String role,
      Map<String, int> a,
      Map<String, int> b,
    ) sync* {
      for (final id in {...a.keys, ...b.keys}) {
        if (a[id] != b[id]) {
          yield change('${labels[id]}$role', a[id] ?? 0, b[id] ?? 0);
        }
      }
    }

    final before = old.suggestedAmounts, after = next.suggestedAmounts;
    final was = old.balances[quickMealSelfId] ?? 0,
        now = next.balances[quickMealSelfId] ?? 0;
    final edits = [
      if (was != now) _personalChange(was, now),
      if (old.title != next.title)
        '聚餐名稱　${old.title.isEmpty ? '未命名' : old.title} → ${next.title.isEmpty ? '未命名' : next.title}',
      if (old.mealDate != next.mealDate)
        '用餐日期　${shortDate(old.mealDate)} → ${shortDate(next.mealDate)}',
      if (old.selfShare != next.selfShare)
        change('你的餐費', old.selfShare, next.selfShare),
      if (old.total != next.total) change('帳單總額', old.total, next.total),
      for (final id in names.keys)
        if (!old.people.containsKey(id))
          '新增出席 · ${labels[id]}'
        else if (!next.people.containsKey(id))
          '取消出席 · ${labels[id]}',
      ...cash('交付', old.payments, next.payments),
      ...cash('拿找零', old.changeReceived, next.changeReceived),
    ];
    final suggestions = [
      for (final ids in {...before.keys, ...after.keys})
        if (!before.containsKey(ids))
          '新增 · ${pair(ids)}　${Money.format(after[ids]!)}'
        else if (!after.containsKey(ids))
          '不再建議 · ${pair(ids)}　${Money.format(before[ids]!)}'
        else if (before[ids] != after[ids])
          change(pair(ids), before[ids]!, after[ids]!),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (reviewCount > 0)
          Text('有 $reviewCount 筆舊收付款標記與新清單不同。更新後會保留供你核對，不會算入新進度。'),
        if (edits.isEmpty && suggestions.isEmpty) const Text('這餐沒有變更。'),
        for (final line in edits)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: LedgerAmount.detail(line),
          ),
        if (old.selfShare > 0 && old.selfShare == next.selfShare)
          Text('你的餐費仍是 ${Money.format(next.selfShare)}'),
        if (old.recordedAsPersonalExpense && !next.recordedAsPersonalExpense)
          const Text('更新後沒有本人的分攤金額，這餐會從「我的支出」移除。')
        else if (next.recordedAsPersonalExpense)
          const Text('這餐會繼續記入「我的支出」。'),
        if (suggestions.isNotEmpty) ...[
          const SectionTitle('轉帳建議變更'),
          for (final line in suggestions)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: LedgerAmount.detail(line),
            ),
        ] else
          const Text('轉帳建議沒有變更。'),
        Semantics(
          expanded: expanded,
          child: TextButton.icon(
            onPressed: () => setState(() => expanded = !expanded),
            icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
            label: const Text('更新後的轉帳清單'),
          ),
        ),
        if (expanded) ...[
          if (after.isEmpty) const Text('本次無須轉帳'),
          for (final e in after.entries)
            LedgerAmount.detail('${pair(e.key)}　${Money.format(e.value)}'),
        ],
        const Text('確認後會更新原本這餐，不會自動分享或登記還款。'),
      ],
    );
  }
}
