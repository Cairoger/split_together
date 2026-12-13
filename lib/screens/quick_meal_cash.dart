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

  _CashDraft._copy(_CashDraft source) : _savedChange = source._savedChange {
    payers.addAll(source.payers);
    receivers.addAll(source.receivers);
  }

  void removeAttendee(String id, String billText) {
    selectReceiver(id, false);
    if (payers.containsKey(id)) {
      selectPayer(id, false);
      clearUnneededChange(billText);
    }
  }

  // 預覽和確認共用同一個移除動作，包含單人自動付全額與單人領取全部找零。
  List<String> removalEffects(
    String id,
    String billText,
    Map<String, String> names,
  ) {
    int? bill;
    try {
      bill = Money.parseTwd(billText);
    } on FormatException {
      // 帳單未填妥時仍須保護已輸入的交付或找零草稿。
    }
    final after = _CashDraft._copy(this)..removeAttendee(id, billText);
    final beforePaid = payments(bill);
    final afterPaid = after.payments(bill);
    int? due(_CashInputs input) =>
        bill == null || input.errors.isNotEmpty ? null : input.sum - bill;
    final beforeDue = due(beforePaid);
    final afterDue = due(afterPaid);
    final beforeChange = change(beforeDue ?? 0);
    final afterChange = after.change(afterDue ?? 0);
    String? value(
      Map<String, String> drafts,
      _CashInputs amounts,
      String person,
    ) {
      final amount = amounts.amounts[person];
      if (amount != null) return Money.format(amount);
      final text = drafts[person]?.trim() ?? '';
      return text.isEmpty ? null : '「$text」';
    }

    final effects = <String>[];
    for (final person in payers.keys) {
      final old = value(payers, beforePaid, person);
      if (person == id && old != null) {
        effects.add('移除${names[person]}的交付 $old。');
      }
      if (person != id &&
          after.payers.length == 1 &&
          payers.length > 1 &&
          (old != null || value(payers, beforePaid, id) != null)) {
        final full = bill == null ? '帳單全額' : '全額 ${Money.format(bill)}';
        effects.add(
          '只剩${names[person]}先付，將改為支付$full${old == null ? "" : "（原交付 $old）"}。',
        );
      }
    }
    for (final person in receivers.keys) {
      final old = value(receivers, beforeChange, person);
      final next = value(after.receivers, afterChange, person);
      if (old == next) continue;
      effects.add(
        next == null
            ? '清除${names[person]}的找零 $old。'
            : '${names[person]}的找零${old == null ? "" : "由 $old "}改為 $next。',
      );
    }
    if (effects.isEmpty) return effects;
    if (after.payers.isEmpty) {
      effects.add('請重新選擇付款人。');
    } else if (after.payers.length > 1 && afterDue != null) {
      effects.add(
        afterDue < 0
            ? '移除後還差 ${Money.format(-afterDue)}。'
            : afterDue == 0
            ? '移除後剛好付清。'
            : '移除後應找 ${Money.format(afterDue)}，請核對找零分配。',
      );
    }
    return effects;
  }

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

// 長姓名留縮寫幫助核對，頭像及姓名都不參與身分判斷。
class _MealAvatar extends StatelessWidget {
  const _MealAvatar(this.id, this.name, {this.size = 38});
  final String id, name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final portrait = TableAvatar(id: id, size: size);
    final letters = name.trim().characters;
    if (letters.length <= 4) return portrait;
    final colors = Theme.of(context).colorScheme;
    final initial = letters.first == '小' || letters.first == '阿'
        ? letters.elementAt(1)
        : letters.first;
    return ExcludeSemantics(
      child: Stack(
        alignment: Alignment.topLeft,
        children: [
          portrait,
          CircleAvatar(
            radius: 10,
            backgroundColor: colors.primaryContainer,
            foregroundColor: colors.onPrimaryContainer,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                initial,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CashName extends StatelessWidget {
  const _CashName(this.id, this.name, {this.role});
  final String id, name;
  final String? role;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      _MealAvatar(id, name),
      const SizedBox(width: 8),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              name,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            if (role != null)
              Text(
                role!,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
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
    this.rowKeys,
  });

  final Map<String, String> people, drafts, errors;
  final bool isChange, saving;
  final int? bill;
  final ValueChanged<String>? onReplace;
  final VoidCallback? onPaymentsDone;
  final Map<String, GlobalKey>? rowKeys;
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
        start: 4,
        end: 8,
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
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 14,
            ),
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
    final colors = Theme.of(context).colorScheme;
    final tile = CheckboxListTile(
      key: ValueKey('meal-${isChange ? 'change' : 'payer'}-$id'),
      controlAffinity: ListTileControlAffinity.leading,
      contentPadding: EdgeInsets.zero,
      minTileHeight: 48,
      selected: selected,
      selectedTileColor: Colors.transparent,
      checkboxShape: const CircleBorder(),
      title: _CashName(
        id,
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
    final replace = IconButton(
      key: ValueKey('meal-replace-payer-$id'),
      tooltip: '更換付款人$name',
      onPressed: saving ? null : () => onReplace!(id),
      icon: Icon(Icons.expand_more_rounded, color: colors.primary),
    );
    return Row(
      children: [
        Expanded(child: tile),
        replace,
      ],
    );
  }

  Widget _changeChoices(BuildContext context, double width) {
    final colors = Theme.of(context).colorScheme;
    final scale = MediaQuery.textScalerOf(context).scale(16);
    final compact =
        scale <= 18 &&
        people.values.every((name) => name.characters.length <= 2);
    final columns = compact
        ? ((width + 6) / (48 + scale * 2 + 6)).floor().clamp(1, people.length)
        : 1;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final person in people.entries)
          SizedBox(
            width: (width - 6 * (columns - 1)) / columns,
            child: Material(
              clipBehavior: Clip.antiAlias,
              animationDuration: WarmMotion.reduced(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 160),
              color: drafts.containsKey(person.key)
                  ? colors.primaryContainer
                  : colors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: drafts.containsKey(person.key)
                      ? colors.primary
                      : colors.outlineVariant,
                ),
              ),
              child: compact
                  ? CheckboxListTile(
                      key: ValueKey('meal-change-${person.key}'),
                      value: drafts.containsKey(person.key),
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                      minTileHeight: 48,
                      title: Text(
                        person.value,
                        style: Theme.of(context).textTheme.titleSmall,
                        semanticsLabel: '${person.value}拿找零',
                      ),
                      onChanged: saving
                          ? null
                          : (yes) => onSelected(person.key, yes!),
                    )
                  : _person(context, person.key, person.value),
            ),
          ),
      ],
    );
  }

  Widget _payerRow(BuildContext context, double width, String id, String name) {
    final selected = drafts.containsKey(id);
    // 維持固定的展收節點和金額欄，調整選項或切換版面時保留游標及焦點。
    final inline =
        drafts.length > 1 &&
        width >= 336 &&
        name.characters.length <= 3 &&
        MediaQuery.textScalerOf(context).scale(16) <= 18;
    return Flex(
      key: ValueKey(id),
      direction: inline ? Axis.horizontal : Axis.vertical,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: inline
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.stretch,
      children: [
        Flexible(
          flex: inline ? 55 : 0,
          fit: FlexFit.tight,
          child: selected
              ? _person(context, id, name)
              : const SizedBox.shrink(),
        ),
        Flexible(
          flex: inline ? 45 : 0,
          fit: FlexFit.tight,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(key: rowKeys?[id]),
              _CashReveal(
                key: ValueKey('meal-payment-field-$id'),
                expand: true,
                child: _amountField(context, id, name),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: TextFieldTapRegion(
        child: Material(
          type: MaterialType.transparency,
          child: ListTileTheme.merge(
            minLeadingWidth: 0,
            horizontalTitleGap: 0,
            child: LayoutBuilder(
              builder: (context, box) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (isChange) _changeChoices(context, box.maxWidth),
                  for (final person in people.entries)
                    if (!isChange)
                      _payerRow(context, box.maxWidth, person.key, person.value)
                    else if (drafts.containsKey(person.key) &&
                        drafts.length > 1)
                      Column(
                        key: ValueKey(person.key),
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const SizedBox(height: 8),
                          SizedBox(key: rowKeys?[person.key]),
                          _CashName(person.key, person.value, role: '拿找零'),
                          _amountField(context, person.key, person.value)!,
                        ],
                      ),
                ],
              ),
            ),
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
    if (WarmMotion.reduced(context)) {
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
