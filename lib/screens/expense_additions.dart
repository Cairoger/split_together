import 'package:material_ui/material_ui.dart';

import '../domain.dart';
import '../ui.dart';
import '../warm_ui.dart';
import 'expense_visuals.dart';

class ExpenseAdditions extends StatelessWidget {
  const ExpenseAdditions({
    super.key,
    required this.members,
    required this.drafts,
    required this.shared,
    required this.onChange,
  });

  final List<Member> members;
  final Map<String, String> drafts;
  final int? shared;
  final void Function(String id, String? text) onChange;

  static Map<String, int> amounts(
    List<Member> members,
    Map<String, String> drafts,
  ) {
    final result = <String, int>{};
    for (final member in members) {
      final text = drafts[member.id];
      if (text == null) continue;
      try {
        result[member.id] = Money.parseTwd(text);
      } on FormatException {
        throw FormatException('請輸入${member.name}的加點金額，或移除這筆加點。');
      }
    }
    return result;
  }

  Future<void> _choose(BuildContext context) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final id = await showDialog<String>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: const Text('誰有加點？'),
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 24),
            child: Text('加點由本人負擔，帳單扣除加點後，剩下的金額由所有分攤者平分。'),
          ),
          for (final member in members.where((m) => !drafts.containsKey(m.id)))
            SimpleDialogOption(
              key: ValueKey('add-extra-${member.id}'),
              onPressed: () => Navigator.pop(dialog, member.id),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  children: [
                    MemberPortrait(member, size: 32),
                    const SizedBox(width: 10),
                    Expanded(child: Text(member.name)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
    if (context.mounted && id != null) {
      WarmMotion.select();
      onChange(id, '');
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = members.where((m) => drafts.containsKey(m.id)).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final m in selected)
          Padding(
            key: ValueKey(m.id),
            padding: const EdgeInsets.only(top: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${m.name}的加點'),
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        label: '${m.name}的加點金額',
                        child: TextFormField(
                          key: ValueKey('extra-amount-${m.id}'),
                          initialValue: drafts[m.id],
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            prefixText: r'NT$ ',
                            hintText: '加點金額',
                          ),
                          onChanged: (value) => onChange(m.id, value),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '移除${m.name}的加點',
                      icon: const Icon(Icons.remove_circle_outline),
                      onPressed: () {
                        WarmMotion.select();
                        onChange(m.id, null);
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        if (selected.length < members.length)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _choose(context),
              icon: const Icon(Icons.add),
              label: const Text('新增個人加點'),
            ),
          ),
        if (selected.isNotEmpty && shared != null)
          LedgerAmount.detail(
            '扣除加點後，${Money.format(shared!)} 由 ${members.length} 人平分',
          ),
      ],
    );
  }
}
