part of 'quick_meal_screen.dart';

// 保留文字草稿，包括輸入到一半的小數。只有合法金額才計入交付或找零的合計。
class _CashInputs {
  _CashInputs(Map<String, String> drafts, {Map<String, int> saved = const {}}) {
    for (final entry in drafts.entries) {
      if (entry.value.trim().isEmpty) {
        errors[entry.key] = '請輸入金額。';
        continue;
      }
      // 舊餐可能有超過單筆輸入上限的合法找零，保留原數字的精度。
      final previous = saved[entry.key];
      if (previous != null && entry.value == Money.input(previous)) {
        amounts[entry.key] = previous;
        continue;
      }
      try {
        amounts[entry.key] = Money.parse(entry.value);
      } on FormatException catch (error) {
        errors[entry.key] = error.message;
      }
    }
  }

  _CashInputs.automatic(String id, int? amount) {
    if (amount != null) amounts[id] = amount;
  }

  final amounts = <String, int>{};
  final errors = <String, String>{};
  int get sum => amounts.values.fold(0, (a, b) => a + b);
}

class _CashDraft {
  _CashDraft(QuickMeal? meal)
    : _savedChange = meal?.changeReceived ?? const {} {
    if (meal == null) return;
    for (final entry in meal.payments.entries) {
      payers[entry.key] = meal.payments.length == 1
          ? ''
          : Money.input(entry.value);
    }
    for (final entry in _savedChange.entries) {
      receivers[entry.key] = _savedChange.length == 1
          ? ''
          : Money.input(entry.value);
    }
  }

  final Map<String, int> _savedChange;
  final payers = <String, String>{};
  final receivers = <String, String>{};

  void selectPayer(String id, bool selected) {
    if (selected) {
      payers[id] = '';
    } else {
      payers.remove(id);
    }
    if (payers.length < 2) {
      payers.updateAll((_, _) => '');
      receivers.clear();
    }
  }

  void selectReceiver(String id, bool selected) {
    if (selected) {
      receivers[id] = '';
    } else {
      receivers.remove(id);
    }
    if (receivers.length == 1) receivers.updateAll((_, _) => '');
  }

  _CashInputs payments(int? bill) => payers.length == 1
      ? _CashInputs.automatic(payers.keys.single, bill)
      : _CashInputs(payers);

  _CashInputs change(int due) {
    if (due <= 0) return _CashInputs({});
    return receivers.length == 1
        ? _CashInputs.automatic(receivers.keys.single, due)
        : _CashInputs(receivers, saved: _savedChange);
  }

  // 改成剛好付清或不足時，已消失的找零選項不能在稍後又被套用。
  void clearUnneededChange(String billText) {
    if (receivers.isEmpty) return;
    final int bill;
    try {
      bill = Money.parse(billText);
    } on FormatException {
      return;
    }
    final paid = payments(bill);
    if (paid.errors.isEmpty && paid.sum <= bill) receivers.clear();
  }
}

class _CashPeople extends StatelessWidget {
  const _CashPeople({
    required this.people,
    required this.drafts,
    required this.errors,
    required this.isChange,
    required this.saving,
    required this.onSelected,
    required this.onAmount,
  });

  final Map<String, String> people, drafts, errors;
  final bool isChange, saving;
  final void Function(String, bool) onSelected;
  final void Function(String, String) onAmount;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final person in people.entries)
        Column(
          key: ValueKey(person.key),
          children: [
            CheckboxListTile(
              key: ValueKey(
                'meal-${isChange ? 'change' : 'payer'}-${person.key}',
              ),
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(person.value),
              value: drafts.containsKey(person.key),
              onChanged: saving ? null : (yes) => onSelected(person.key, yes!),
            ),
            if (drafts.length > 1 && drafts.containsKey(person.key))
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 16, bottom: 8),
                child: TextFormField(
                  key: ValueKey(
                    'meal-${isChange ? 'change' : 'payer'}-amount-${person.key}',
                  ),
                  initialValue: drafts[person.key],
                  readOnly: saving,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: isChange
                        ? '${person.value}拿到的找零'
                        : '${person.value}交給店家多少',
                    prefixText: r'NT$ ',
                    errorText: errors[person.key],
                    errorMaxLines: 3,
                  ),
                  onChanged: (value) => onAmount(person.key, value),
                ),
              ),
          ],
        ),
    ],
  );
}
