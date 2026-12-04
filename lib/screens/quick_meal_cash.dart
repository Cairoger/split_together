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
        amounts[entry.key] = Money.parseTwd(entry.value);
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
      bill = Money.parseTwd(billText);
    } on FormatException {
      return;
    }
    final paid = payments(bill);
    if (paid.errors.isEmpty && paid.sum <= bill) receivers.clear();
  }
}

// 頭像只輔助辨認。姓名和操作由旁邊的文字完整顯示、報讀。
class _MealAvatar extends StatelessWidget {
  const _MealAvatar(this.name);
  final String name;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final letters = name.trim().characters;
    final skipNicknamePrefix =
        letters.length > 1 && (letters.first == '小' || letters.first == '阿');
    final initial = letters.isEmpty
        ? '？'
        : skipNicknamePrefix
        ? letters.elementAt(1)
        : letters.first;
    return ExcludeSemantics(
      child: Container(
        width: 28,
        height: 28,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: theme.colorScheme.secondaryContainer,
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            initial,
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.onSecondaryContainer,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class _CashName extends StatelessWidget {
  const _CashName(this.name, {this.role});
  final String name;
  final String? role;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      _MealAvatar(name),
      const SizedBox(width: 8),
      Expanded(
        child: Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(name),
            if (role != null)
              Text(
                role!,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: Theme.of(context).colorScheme.onPrimaryContainer,
                ),
              ),
          ],
        ),
      ),
    ],
  );
}

class _CashPeople extends StatelessWidget {
  const _CashPeople({
    super.key,
    required this.people,
    required this.drafts,
    required this.errors,
    required this.isChange,
    required this.saving,
    required this.onSelected,
    required this.onAmount,
    this.bill,
    this.onReplace,
    this.onPaymentsDone,
  });

  final Map<String, String> people, drafts, errors;
  final bool isChange, saving;
  final int? bill;
  final ValueChanged<String>? onReplace;
  final VoidCallback? onPaymentsDone;
  final void Function(String, bool) onSelected;
  final void Function(String, String) onAmount;

  Widget? _amountField(BuildContext context, String id, String name) {
    if (drafts.length < 2 || !drafts.containsKey(id)) {
      return null;
    }
    final last = id == people.keys.lastWhere(drafts.containsKey);
    return Padding(
      // 外框的浮動標籤會繪製於欄位上緣之外；也要保留放大後的空間給展收裁切區。
      padding: EdgeInsetsDirectional.only(
        start: 16,
        top: MediaQuery.textScalerOf(context).scale(12),
        bottom: 8,
      ),
      // 讓「下一個」依畫面順序走訪金額，略過穿插的勾選及更換按鈕。
      child: FocusTraversalOrder(
        order: const NumericFocusOrder(1),
        child: TextFormField(
          key: ValueKey('meal-${isChange ? 'change' : 'payer'}-amount-$id'),
          initialValue: drafts[id],
          // 單行欄位會移除貼上的換行，把兩筆金額串成一筆。
          maxLines: null,
          textInputAction: last ? TextInputAction.done : TextInputAction.next,
          onEditingComplete: () {
            if (saving) return;
            if (!last) {
              if (!errors.containsKey(id)) FocusScope.of(context).nextFocus();
              return;
            }
            FocusManager.instance.primaryFocus?.unfocus();
            if (errors.isEmpty) onPaymentsDone?.call();
          },
          readOnly: saving,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            label: Text(
              isChange ? '拿到的找零' : '交給店家多少',
              semanticsLabel: isChange ? '$name拿到的找零' : '$name交給店家多少',
            ),
            floatingLabelBehavior: FloatingLabelBehavior.always,
            prefixText: drafts[id]!.trimLeft().toUpperCase().startsWith(r'NT$')
                ? null
                : r'NT$ ',
            errorText: errors[id],
            errorMaxLines: 3,
          ),
          onChanged: (value) => onAmount(id, value),
        ),
      ),
    );
  }

  Widget _person(BuildContext context, String id, String name) {
    final selected = drafts.containsKey(id);
    final singlePayer = !isChange && drafts.length == 1;
    final tile = CheckboxListTile(
      key: ValueKey('meal-${isChange ? 'change' : 'payer'}-$id'),
      controlAffinity: ListTileControlAffinity.leading,
      contentPadding: EdgeInsets.zero,
      minTileHeight: 48,
      selected: selected,
      selectedTileColor: Theme.of(context).colorScheme.primaryContainer,
      title: _CashName(
        name,
        role: selected && !singlePayer ? (isChange ? '拿找零' : '先付') : null,
      ),
      subtitle: singlePayer
          ? LedgerAmount(bill == null ? '先付全額' : '先付全額 ${Money.format(bill!)}')
          : null,
      value: selected,
      onChanged: saving ? null : (yes) => onSelected(id, yes!),
    );
    if (onReplace == null) return tile;
    final replace = TextButton(
      key: ValueKey('meal-replace-payer-$id'),
      onPressed: saving ? null : () => onReplace!(id),
      child: Semantics(
        label: '更換付款人$name',
        excludeSemantics: true,
        child: const Text('更換'),
      ),
    );
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < 340 ||
            MediaQuery.textScalerOf(context).scale(16) > 22) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              tile,
              Align(alignment: Alignment.centerRight, child: replace),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: tile),
            replace,
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: TextFieldTapRegion(
        child: Material(
          type: MaterialType.transparency,
          clipBehavior: Clip.hardEdge,
          child: Column(
            children: [
              for (final person in people.entries)
                Column(
                  key: ValueKey(person.key),
                  children: [
                    if (isChange || drafts.containsKey(person.key))
                      _person(context, person.key, person.value),
                    if (isChange)
                      _amountField(context, person.key, person.value) ??
                          const SizedBox.shrink()
                    else
                      // 保留每位出席者的動畫位置，切回單人時兩個欄位都能收合。
                      _CashReveal(
                        key: ValueKey('meal-payment-field-${person.key}'),
                        expand: true,
                        child: _amountField(context, person.key, person.value),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CashReveal extends StatelessWidget {
  const _CashReveal({super.key, required this.child, this.expand = false});

  final Widget? child;
  final bool expand;

  static Widget _expand(Widget child, Animation<double> progress) =>
      SizeTransition(
        sizeFactor: progress,
        alignment: Alignment.topCenter,
        child: child,
      );

  // 退場的舊內容可以繼續繪製，但要立即退出點擊、鍵盤焦點與報讀。
  static Widget _layout(Widget? current, List<Widget> previous) => Stack(
    alignment: AlignmentDirectional.topStart,
    children: [
      for (final outgoing in previous)
        ExcludeFocus(
          key: outgoing.key,
          child: ExcludeSemantics(child: IgnorePointer(child: outgoing)),
        ),
      current ?? const SizedBox.shrink(),
    ],
  );

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.reduceMotionOf(context)) {
      return child ?? const SizedBox.shrink();
    }
    return AnimatedSwitcher(
      duration: Duration(milliseconds: expand ? 180 : 160),
      switchInCurve: expand ? Curves.easeOutCubic : Curves.linear,
      switchOutCurve: expand ? Curves.easeOutCubic : Curves.linear,
      transitionBuilder: expand
          ? _expand
          : AnimatedSwitcher.defaultTransitionBuilder,
      layoutBuilder: _layout,
      child: child,
    );
  }
}
