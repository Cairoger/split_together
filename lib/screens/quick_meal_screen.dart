import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart' show DatabaseException;

import '../data/repository.dart';
import '../domain.dart';
import '../state.dart';
import '../ui.dart';
import '../warm_ui.dart';
import 'expense_screens.dart' show LedgerDateField;
import 'friends_screen.dart' show confirmFriendName;
import 'group_screens.dart' show editName;
import 'meal_presets_screen.dart';
import 'quick_meal_result_screen.dart';
import 'quick_meal_changes.dart';

part 'quick_meal_cash.dart';

class _BillPanel extends StatelessWidget {
  const _BillPanel({
    required this.controller,
    required this.focusNode,
    required this.readOnly,
    required this.error,
    required this.date,
    required this.onChanged,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool readOnly;
  final String? error;
  final Widget date;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final amount = controller.text.trimLeft();
    final color = theme.colorScheme.onPrimaryContainer;
    return WarmPanel(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 0),
      child: LayoutBuilder(
        builder: (context, box) {
          // 字級放大或金額較長時，優先保留金額、游標及錯誤訊息的空間。
          final showArt =
              box.maxWidth >= 310 &&
              scaler.scale(16) <= 19 &&
              amount.length <= 6 &&
              error == null;
          return Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      key: const ValueKey('meal-amount'),
                      controller: controller,
                      focusNode: focusNode,
                      maxLines: null,
                      readOnly: readOnly,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      textInputAction: TextInputAction.done,
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: color,
                      ),
                      decoration: InputDecoration(
                        labelText: '帳單總額',
                        floatingLabelBehavior: FloatingLabelBehavior.always,
                        floatingLabelStyle: theme.textTheme.titleLarge
                            ?.copyWith(
                              color: color,
                              fontWeight: FontWeight.w700,
                            ),
                        hintText: '0',
                        filled: false,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(vertical: 6),
                        enabledBorder: InputBorder.none,
                        focusedBorder: UnderlineInputBorder(
                          borderSide: BorderSide(
                            color: theme.colorScheme.primary,
                            width: 2,
                          ),
                        ),
                        prefixText: amount.toUpperCase().startsWith(r'NT$')
                            ? null
                            : r'NT$',
                        suffixIcon: showArt
                            ? const Icon(Icons.edit_outlined, size: 22)
                            : null,
                        suffixIconConstraints: const BoxConstraints(
                          minWidth: 28,
                        ),
                        prefixStyle: theme.textTheme.headlineSmall?.copyWith(
                          color: color,
                          fontWeight: FontWeight.w800,
                        ),
                        errorText: error,
                        errorMaxLines: 4,
                      ),
                      onChanged: onChanged,
                    ),
                    OutlinedButtonTheme(
                      data: OutlinedButtonThemeData(
                        style: theme.outlinedButtonTheme.style?.copyWith(
                          padding: const WidgetStatePropertyAll(
                            EdgeInsets.zero,
                          ),
                          side: const WidgetStatePropertyAll(BorderSide.none),
                          iconSize: const WidgetStatePropertyAll(17),
                          textStyle: const WidgetStatePropertyAll(
                            TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ),
                      child: date,
                    ),
                  ],
                ),
              ),
              if (showArt)
                TableArt(
                  TablePicture.hotpot,
                  width: (box.maxWidth - scaler.scale(175)).clamp(80.0, 158.0),
                  height: 96,
                ),
            ],
          );
        },
      ),
    );
  }
}

class _AttendeeLabel extends StatelessWidget {
  const _AttendeeLabel({
    required this.id,
    required this.name,
    required this.selected,
  });

  final String id, name;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    // FilterChip 本身的預設單行限制不應截斷姓名。
    final label = DefaultTextStyle(
      style: theme.textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w700),
      child: Text(
        name,
        textAlign: TextAlign.center,
        semanticsLabel: selected ? '移除出席者$name' : '加入出席者$name',
      ),
    );
    if (!selected) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _MealAvatar(id, name, size: 32),
            const SizedBox(width: 8),
            Flexible(child: label),
          ],
        ),
      );
    }

    final diameter = ((MediaQuery.sizeOf(context).width - 62) / 4).clamp(
      54.0,
      76.0,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            alignment: Alignment.bottomRight,
            children: [
              _MealAvatar(id, name, size: diameter),
              TweenAnimationBuilder<double>(
                duration: WarmMotion.reduced(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                curve: Curves.easeOutBack,
                tween: Tween(begin: 0.4, end: 1),
                builder: (context, value, child) =>
                    Transform.scale(scale: value, child: child),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surface,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.check_circle_rounded,
                    size: 24,
                    color: colors.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          label,
        ],
      ),
    );
  }
}

class QuickMealScreen extends StatefulWidget {
  const QuickMealScreen({super.key, this.originalMeal});

  final QuickMeal? originalMeal;

  @override
  State<QuickMealScreen> createState() => _QuickMealScreenState();
}

class _QuickMealScreenState extends State<QuickMealScreen> {
  late final _draftId = widget.originalMeal?.id ?? newId();
  late final _createdAt =
      widget.originalMeal?.createdAt ?? DateTime.now().toUtc();
  late final DateTime _initialDay =
      widget.originalMeal?.mealDate ?? DateUtils.dateOnly(_createdAt.toLocal());
  late DateTime _mealDay = _initialDay;
  late final _title = TextEditingController(text: widget.originalMeal?.title);
  int _nextGuestNumber = 1;
  final _attendees = <String>{};
  final _guests = <String, String>{};
  final _amount = TextEditingController();
  final _billFocus = FocusNode();
  final _friendSearch = TextEditingController();
  bool _searchingFriends = false;
  final _paymentSummary = GlobalKey();

  void _showPaymentSummary() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _paymentSummary.currentContext;
      if (target != null) Scrollable.ensureVisible(target);
    });
  }

  late final _cash = _CashDraft(widget.originalMeal);
  String? _saveError;
  bool _conflict = false;
  QuickMeal? _committed;
  bool _usedLastAttendees = false;
  String? _attendanceNotice;
  bool _payerWasRemoved = false;
  Set<String>? _pendingPayers;
  final _billSection = GlobalKey();
  final _attendanceSection = GlobalKey();
  final _payerSection = GlobalKey();
  final _payerSelection = GlobalKey();
  final _changeSection = GlobalKey();
  final _payerRows = <String, GlobalKey>{};
  Map<String, GlobalKey>? _changeRows;

  void _goTo(GlobalKey target) {
    FocusManager.instance.primaryFocus?.unfocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final anchor = target.currentContext;
      if (anchor != null) Scrollable.ensureVisible(anchor);
    });
  }

  bool _editedAmount = false;
  bool _saving = false;
  bool _confirming = false;

  @override
  void initState() {
    super.initState();
    final original = widget.originalMeal;
    if (original != null) {
      _amount.text = Money.input(original.total);
      _attendees.addAll(original.people.keys);
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _friendSearch.dispose();
    _billFocus.dispose();
    _amount.dispose();
    super.dispose();
  }

  Map<String, String> _choices(
    Map<String, String> friends,
    List<QuickMeal> history,
  ) {
    final ids = <String>{quickMealSelfId};
    for (final meal in history) {
      ids.addAll(meal.people.keys.where(friends.containsKey));
      if (ids.length == friends.length) break;
    }
    ids.addAll(friends.keys);
    final choices = <String, String>{...?widget.originalMeal?.people};
    final names = {...choices.values, ...friends.values, ..._guests.values};
    final used = choices.values.toSet();
    void addOption(String id, String name, String kind) {
      if (choices.containsKey(id)) return;
      var label = name;
      if (used.contains(label)) {
        var number = 1;
        do {
          label = '$name（$kind ${number++}）';
        } while (names.contains(label) || used.contains(label));
      }
      used.add(label);
      choices[id] = label;
    }

    for (final id in ids) {
      addOption(id, friends[id]!, id == quickMealSelfId ? '本人' : '朋友');
    }
    for (final guest in _guests.entries) {
      addOption(guest.key, guest.value, '臨時');
    }
    return choices;
  }

  Future<void> _choosePreset() async {
    FocusScope.of(context).unfocus();
    final preset = await openPage<MealPreset>(
      context,
      MealPresetsScreen(attendees: _attendees.toList()),
    );
    if (!mounted || preset == null) return;
    final people = AppScope.of(context).data.quickMealPeople;
    final ids = preset.memberIds.where(people.containsKey).toList();
    _addAttendees(ids, preset.memberIds.length - ids.length);
  }

  void _addAttendees(List<String> ids, int skipped, {bool fromLast = false}) {
    if (_saving || (fromLast && _usedLastAttendees)) return;
    WarmMotion.select();
    _billFocus.unfocus();
    setState(() {
      final before = _attendees.length;
      _attendees.addAll(ids);
      final added = _attendees.length - before;
      final note = skipped == 0 ? '' : '略過 $skipped 位，可手動補上。';
      if (fromLast) _usedLastAttendees = true;
      _attendanceNotice = '已新增 $added 位出席者。$note';
      _saveError = null;
    });
  }

  Future<void> _selectAttendee(
    String id,
    bool selected,
    Map<String, String> attending,
  ) async {
    if (!selected) {
      final effects = _cash.removalEffects(id, _amount.text, attending);
      if (effects.isNotEmpty) {
        final accepted = await confirmAction(
          context,
          '移除${attending[id]}的出席？',
          effects.join('\n'),
          '確認移除',
        );
        if (!mounted || !accepted) return;
      }
    }
    WarmMotion.select();
    _billFocus.unfocus();
    setState(() {
      _attendanceNotice = null;
      if (selected) {
        _attendees.add(id);
      } else {
        _attendees.remove(id);
        _pendingPayers?.remove(id);
        final wasPayer = _cash.payers.containsKey(id);
        _cash.removeAttendee(id, _amount.text);
        if (_cash.payers.isEmpty) {
          _pendingPayers = null;
          if (wasPayer) _payerWasRemoved = true;
        } else if (_attendees.length == _cash.payers.length) {
          _pendingPayers = null;
        }
      }
      _saveError = null;
    });
  }

  void _editCash(VoidCallback edit) {
    setState(() {
      edit();
      _cash.clearUnneededChange(_amount.text);
      _saveError = null;
    });
  }

  void _selectPayer(String id, bool selected) {
    WarmMotion.select();
    _billFocus.unfocus();
    _editCash(() {
      _cash.selectPayer(id, selected);
      _pendingPayers = null;
      _payerWasRemoved = false;
    });
  }

  Widget _payerChoices(Map<String, String> candidates) {
    final firstPayer = _cash.payers.isEmpty;
    final pending = _pendingPayers;
    return TextFieldTapRegion(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (firstPayer) const Text('選一位就會帶入全額，也可以再新增付款人。'),
          if (pending != null) const Text('可勾選多位，確認後才加入付款人。'),
          if (firstPayer || pending != null)
            for (final person in candidates.entries)
              CheckboxListTile(
                key: ValueKey('meal-payer-${person.key}'),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                title: _CashName(person.key, person.value),
                value: pending?.contains(person.key) ?? false,
                onChanged: _saving
                    ? null
                    : (yes) {
                        if (pending == null) {
                          _selectPayer(person.key, true);
                        } else {
                          WarmMotion.select();
                          setState(() {
                            if (yes!) {
                              pending.add(person.key);
                            } else {
                              pending.remove(person.key);
                            }
                          });
                        }
                      },
              ),
          if (pending != null)
            OutlinedButton(
              key: const ValueKey('meal-confirm-payers'),
              onPressed: pending.isEmpty || _saving
                  ? null
                  : () => _editCash(() {
                      WarmMotion.select();
                      for (final id in pending.where(candidates.containsKey)) {
                        _cash.selectPayer(id, true);
                      }
                      _pendingPayers = null;
                      _payerWasRemoved = false;
                    }),
              child: const Text('確認加入付款人'),
            ),
        ],
      ),
    );
  }

  Future<void> _replacePayer(String id, Map<String, String> candidates) async {
    final replacement = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheet) => ListView(
        shrinkWrap: true,
        padding: LedgerStyle.pagePadding,
        children: [
          const SectionTitle('更換付款人'),
          if (_cash.payers.length > 1) const Text('這筆交付金額會改記在選定的人名下。'),
          for (final person in candidates.entries)
            ListTile(
              key: ValueKey('meal-replacement-${person.key}'),
              title: _CashName(person.key, person.value),
              onTap: () => Navigator.pop(sheet, person.key),
            ),
        ],
      ),
    );
    if (!mounted || replacement == null) return;
    WarmMotion.select();
    _editCash(() {
      final draft = _cash.payers.remove(id)!;
      _cash.payers[replacement] = draft;
      _pendingPayers = null;
    });
  }

  Widget _attendance(
    Map<String, String> people,
    Map<String, String> attending,
    Map<String, String> savedPeople,
  ) {
    final available = people.entries.where(
      (p) => !attending.containsKey(p.key),
    );
    final regular = available.where((p) => savedPeople.containsKey(p.key));
    final query = _friendSearch.text.trim().toLowerCase();
    final candidates = regular.where(
      (p) => p.key == quickMealSelfId || p.value.toLowerCase().contains(query),
    );
    final hasFriends = regular.any((p) => p.key != quickMealSelfId);
    final local = available.where((p) => !savedPeople.containsKey(p.key));
    final style = Theme.of(context).textTheme.titleSmall;

    Widget names(
      Iterable<MapEntry<String, String>> entries, {
      required bool selected,
    }) => Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final person in entries)
          FilterChip(
            key: ValueKey('meal-attendee-${person.key}'),
            showCheckmark: false,
            color: selected
                ? const WidgetStatePropertyAll(Colors.transparent)
                : null,
            side: selected ? BorderSide.none : null,
            padding: EdgeInsets.zero,
            labelPadding: EdgeInsets.zero,
            label: _AttendeeLabel(
              id: person.key,
              name: person.value,
              selected: selected,
            ),
            materialTapTargetSize: MaterialTapTargetSize.padded,
            selected: selected,
            onSelected: _saving
                ? null
                : (yes) => _selectAttendee(person.key, yes, attending),
          ),
      ],
    );

    return TextFieldTapRegion(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (attending.isNotEmpty) names(attending.entries, selected: true),
          if (attending.isNotEmpty && !attending.containsKey(quickMealSelfId))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: WarmPanel(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    Semantics(
                      liveRegion: true,
                      child: const Text('你未出席，仍可幫朋友分帳。'),
                    ),
                    TextButton(
                      onPressed: _saving
                          ? null
                          : () => _selectAttendee(
                              quickMealSelfId,
                              true,
                              attending,
                            ),
                      child: const Text('把我也加進去'),
                    ),
                  ],
                ),
              ),
            ),
          if (regular.isNotEmpty || _searchingFriends) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  regular.any((p) => p.key == quickMealSelfId)
                      ? '自己與常用朋友'
                      : '常用朋友',
                  style: style,
                ),
                if (hasFriends || _searchingFriends)
                  IconButton(
                    tooltip: _searchingFriends ? '收合搜尋' : '搜尋常用朋友',
                    icon: Icon(
                      _searchingFriends ? Icons.expand_less : Icons.search,
                    ),
                    onPressed: _saving
                        ? null
                        : () => setState(() {
                            _searchingFriends = !_searchingFriends;
                            if (!_searchingFriends) _friendSearch.clear();
                          }),
                  ),
              ],
            ),
            if (_searchingFriends) ...[
              TextField(
                key: const ValueKey('meal-friend-search'),
                controller: _friendSearch,
                readOnly: _saving,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  labelText: '搜尋常用朋友',
                  suffixIcon: _friendSearch.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: '清除搜尋',
                          onPressed: _saving
                              ? null
                              : () => setState(_friendSearch.clear),
                          icon: const Icon(Icons.close),
                        ),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              if (query.isNotEmpty &&
                  !candidates.any((p) => p.key != quickMealSelfId))
                Semantics(
                  liveRegion: true,
                  child: const Text('沒有符合的未選朋友，請換個名字或清除搜尋。'),
                ),
            ],
            names(candidates, selected: false),
          ],
          if (local.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('可重新加入這餐', style: style),
            names(local, selected: false),
          ],
        ],
      ),
    );
  }

  Future<void> _addGuest() => editName(
    context,
    title: '只加入這餐',
    initial: '',
    helperText: '不會存進常用朋友。多人可用頓號或換行分隔。',
    maxLines: 3,
    save: (value) async {
      final names = value
          .split(RegExp(r'[、，,\r\n]+'))
          .map((name) => name.trim())
          .where((name) => name.isNotEmpty)
          .toList();
      if (names.isEmpty) throw const FormatException('請輸入參與者的名字。');
      final oldMarks =
          AppScope.of(context).data.mealExtras.marks[_draftId] ?? const [];
      final reserved = {
        for (final m in oldMarks) ...[m.fromId, m.toId],
      };
      setState(() {
        _attendanceNotice = null;
        for (final name in names) {
          String id;
          do {
            id = quickMealGuestId(_draftId, _nextGuestNumber++);
          } while (reserved.contains(id) ||
              (widget.originalMeal?.people.containsKey(id) ?? false));
          _guests[id] = name;
          _attendees.add(id);
        }
        _saveError = null;
      });
    },
  );

  Future<void> _addFriend() async {
    final controller = AppScope.of(context);
    await editName(
      context,
      title: '新增常用朋友',
      confirm: confirmFriendName,
      helperText: '儲存後可在每次聚餐勾選。這餐要出席，請再點選名字。',
      initial: '',
      save: (name) async {
        await controller.change((repo) => repo.createFriend(name));
      },
    );
  }

  Future<void> _showCashExample() => showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      scrollable: true,
      title: const Text('多人付與找零怎麼填？'),
      content: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(r'四人聚餐，帳單 NT$2,196，每人分攤 NT$549。'),
          SectionTitle('先填實際交給店家的錢'),
          Text(
            r'選自己先付，再點「新增付款人」，勾選阿明並確認加入。你交 NT$600，阿明交 NT$1,600，合計 NT$2,200。',
          ),
          SectionTitle(r'找零 NT$4 給了誰？'),
          Text(r'選實際拿到找零的人。即使小安沒有先付，也可以選小安，他會自動帶入 NT$4。多人分拿時，分別填入各自拿到的金額。'),
        ],
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('回到這餐'),
        ),
      ],
    ),
  );

  Future<bool> _confirmUpdate(QuickMeal original, QuickMeal updated) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: const Text('確認更新這餐'),
        content: QuickMealChanges(original: original, updated: updated),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('返回修改'),
          ),
          FilledButton(
            onPressed: () {
              if (ModalRoute.of(dialogContext)?.isCurrent == true) {
                Navigator.pop(dialogContext, true);
              }
            },
            child: const Text('確認更新'),
          ),
        ],
      ),
    );
    return accepted == true;
  }

  Future<bool> _allowSimilar(QuickMeal previous) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('這餐可能已經存過了'),
        content: Text(
          '${previous.displayTitle} · ${shortDate(previous.mealDate)}\n'
          '${Money.format(previous.total)} · ${previous.people.length} 人平分\n\n'
          '最近 5 分鐘內有一餐的用餐日、出席者、總額、交付及找零都相同。查看原紀錄後，這份草稿會保留。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('繼續填寫'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'view'),
            child: const Text('查看舊帳'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'add'),
            child: const Text('仍然新增'),
          ),
        ],
      ),
    );
    if (!mounted) return false;
    if (choice == 'view') {
      await openPage<void>(context, QuickMealResultScreen(meal: previous));
    }
    return choice == 'add';
  }

  Future<void> _save(QuickMeal meal) async {
    if (_saving || _confirming || _conflict || _committed != null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final controller = AppScope.of(context);
    final original = widget.originalMeal;
    final similar = original == null
        ? controller.data.recentDuplicate(meal)
        : null;
    if (original != null || similar != null) {
      _confirming = true;
      try {
        final accepted = original != null
            ? await _confirmUpdate(original, meal)
            : await _allowSimilar(similar!);
        if (!mounted || !accepted) return;
      } finally {
        _confirming = false;
      }
    }
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      if (original == null) {
        await controller.repo.saveQuickMeal(meal);
      } else {
        await controller.repo.updateQuickMeal(original, meal);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _conflict = error is QuickMealConflict;
        // SQLite primary result code 13 is SQLITE_FULL.
        final full = error is DatabaseException && error.getResultCode() == 13;
        _saveError = _conflict
            ? null
            : [
                '這餐尚未儲存，輸入已保留',
                if (full) '裝置空間不足，請先釋放空間。',
                if (error is FormatException) error.message,
              ].join('\n');
      });
      return;
    }
    if (!mounted) return;
    _committed = meal;
    WarmMotion.success();
    await _readSaved(controller);
  }

  Future<void> _readSaved(AppController controller) async {
    final meal = _committed!;
    setState(() => _saving = true);
    try {
      await controller.refresh();
    } catch (_) {
      if (mounted) setState(() => _saving = false);
      return;
    }
    if (!mounted) return;
    final original = widget.originalMeal;
    if (original != null) {
      Navigator.pop(context, meal);
    } else {
      Navigator.of(context).pushReplacement<void, void>(
        MaterialPageRoute(
          builder: (_) => QuickMealResultScreen(meal: meal, justSaved: true),
        ),
      );
    }
  }

  Future<bool> _confirmDiscard() async {
    final editing = widget.originalMeal != null;
    return await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            scrollable: true,
            title: const Text('這餐還沒儲存'),
            content: Text(
              editing ? '離開會捨棄這次修改，原本的聚餐紀錄會保留。' : '離開會捨棄這餐的輸入。已存入常用名單的朋友會保留。',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: Text(editing ? '放棄修改' : '放棄這餐'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('繼續填寫'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _leave({required bool dirty, bool viewLatest = false}) async {
    if (_saving || _confirming || _committed != null) return;
    if (dirty) {
      _confirming = true;
      final discard = viewLatest
          ? await confirmAction(
              context,
              '查看最新版？',
              '這會捨棄目前未儲存的修改，回到最新的分帳結果。',
              '捨棄修改並查看',
            )
          : await _confirmDiscard();
      _confirming = false;
      if (!mounted || !discard) return;
    }
    if (!_conflict) {
      Navigator.pop(context);
      return;
    }
    setState(() => _saving = true);
    try {
      await AppScope.of(context).refresh();
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _saveError = '暫時無法讀取最新版，輸入已保留。';
        });
      }
      return;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    if (_committed != null) {
      final controller = AppScope.of(context);
      return PopScope(
        canPop: !_saving,
        // Leaving after a read failure must not expose the stale ledger.
        onPopInvokedWithResult: (popped, result) {
          if (popped && !_saving) controller.initialize();
        },
        child: Scaffold(
          appBar: AppBar(title: const Text('已儲存')),
          body: PageBody(
            children: [
              Text(_saving ? '正在讀取最新紀錄…' : '這餐已儲存，但暫時無法讀取最新紀錄。'),
              FilledButton(
                onPressed: _saving ? null : () => _readSaved(controller),
                child: const Text('重新讀取'),
              ),
            ],
          ),
        ),
      );
    }
    final theme = Theme.of(context);
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final data = AppScope.of(context).data;
    final savedPeople = data.quickMealPeople;
    final people = _choices(savedPeople, data.quickMeals);
    final lastIds = data.lastSavedMeal?.people.keys ?? const <String>[];
    final reusableIds = lastIds.where(savedPeople.containsKey).toList();
    final attending = {
      for (final person in people.entries)
        if (_attendees.contains(person.key)) person.key: person.value,
    };
    int? total;
    String? amountError;
    if (_amount.text.trim().isNotEmpty) {
      try {
        total = Money.parseTwd(_amount.text);
      } on FormatException catch (error) {
        amountError = error.message;
      }
    } else if (_editedAmount) {
      amountError = '請輸入帳單總額。';
    }
    final candidates = {
      for (final person in attending.entries)
        if (!_cash.payers.containsKey(person.key)) person.key: person.value,
    };
    final paid = _cash.payments(total);
    final difference = total == null || paid.errors.isNotEmpty
        ? null
        : paid.sum - total;
    final changeDue = difference != null && difference > 0 ? difference : 0;
    final change = _cash.change(changeDue);
    final showChange = changeDue > 0;
    final unassigned = changeDue - change.sum;
    // 淡出的舊找零區仍在畫面上，重新展開時要用新的定位點。
    if (showChange) {
      _changeRows ??= <String, GlobalKey>{};
    } else {
      _changeRows = null;
    }
    for (final id in attending.keys) {
      _payerRows.putIfAbsent(id, () => GlobalKey());
      _changeRows?.putIfAbsent(id, () => GlobalKey());
    }
    ({String message, String section, GlobalKey target})? firstIssue() {
      if (total == null) {
        return (message: '請輸入有效的帳單總額', section: '帳單', target: _billSection);
      }
      if (attending.length < 2) {
        return (
          message: '請至少選兩位出席者',
          section: '出席',
          target: _attendanceSection,
        );
      }
      if (_cash.payers.isEmpty) {
        return (message: '請選擇付款人', section: '付款', target: _payerSection);
      }
      for (final id in attending.keys) {
        if (paid.errors.containsKey(id)) {
          return (
            message: '請填妥${attending[id]}的交付金額',
            section: '付款',
            target: _payerRows[id]!,
          );
        }
      }
      if (_pendingPayers?.isNotEmpty ?? false) {
        return (message: '請確認或取消新增付款人', section: '付款', target: _payerSelection);
      }
      if (difference != null && difference < 0) {
        return (
          message: '交付還差 ${Money.format(-difference)}',
          section: '付款',
          target: _payerSection,
        );
      }
      for (final id in attending.keys) {
        if (change.errors.containsKey(id)) {
          return (
            message: '請填妥${attending[id]}的找零金額',
            section: '找零',
            target: _changeRows![id]!,
          );
        }
      }
      if (unassigned != 0) {
        return (
          message: unassigned > 0
              ? '還有 ${Money.format(unassigned)} 找零未分配'
              : '找零超出 ${Money.format(-unassigned)}',
          section: '找零',
          target: _changeSection,
        );
      }
      return null;
    }

    final pending = _pendingPayers;
    final issue = firstIssue();
    final original = widget.originalMeal;
    QuickMeal? preview;
    if (total != null &&
        attending.length >= 2 &&
        _cash.payers.isNotEmpty &&
        paid.errors.isEmpty &&
        difference != null &&
        difference >= 0 &&
        change.errors.isEmpty &&
        unassigned == 0) {
      preview = original == null
          ? QuickMeal(
              id: _draftId,
              createdAt: _createdAt,
              mealDate: _mealDay,
              total: total,
              payments: paid.amounts,
              changeReceived: change.amounts,
              people: attending,
            )
          : original.edited(
              mealDate: _mealDay,
              title: _title.text.trim(),
              total: total,
              payments: paid.amounts,
              changeReceived: change.amounts,
              people: attending,
            );
    }
    // 比對實際內容，忽略選取順序、相同金額的不同寫法及已取消的臨時人選。
    // 舊餐一開始必定有效，因此無法預覽的編輯也需要保護。
    final dirty = original == null
        ? !DateUtils.isSameDay(_mealDay, _initialDay) ||
              _amount.text.trim().isNotEmpty ||
              _attendees.isNotEmpty ||
              _cash.payers.isNotEmpty ||
              _cash.receivers.isNotEmpty
        : preview == null || !original.sameContents(preview);
    final submit = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_conflict)
          Semantics(
            liveRegion: true,
            child: Text(
              '這餐已有更新',
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        if (_saveError != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _saveError!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          ),
        if (!_conflict && issue != null)
          Semantics(
            liveRegion: true,
            child: TextButton(
              onPressed: _saving ? null : () => _goTo(issue.target),
              child: Text(
                '${issue.message}｜前往${issue.section}',
                key: const ValueKey('meal-missing'),
              ),
            ),
          ),
        FilledButton(
          key: const ValueKey('meal-save'),
          onPressed: _saving
              ? null
              : _conflict
              ? () => _leave(dirty: dirty, viewLatest: true)
              : preview == null || issue != null
              ? null
              : () => _save(preview!),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const SizedBox(width: 28),
              Expanded(
                child: Text(
                  _conflict
                      ? '查看最新版'
                      : _saving
                      ? '儲存中…'
                      : _saveError != null
                      ? '再試一次'
                      : original == null
                      ? '儲存並看分帳結果'
                      : '預覽更新結果',
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(width: 4),
              if (_saving)
                const SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                const Icon(Icons.arrow_forward_rounded),
            ],
          ),
        ),
      ],
    );
    return PopScope(
      canPop: !_saving && !_conflict && !dirty,
      onPopInvokedWithResult: (popped, result) {
        if (!popped) _leave(dirty: dirty);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(original == null ? '快速聚餐' : '編輯這餐'),
          actions: [
            if (original == null)
              TextButton.icon(
                icon: MediaQuery.textScalerOf(context).scale(16) <= 21
                    ? const Icon(Icons.history_rounded)
                    : null,
                onPressed: _saving
                    ? null
                    : () => openPage<void>(
                        context,
                        const QuickMealHistoryScreen(),
                      ),
                label: const Text('聚餐紀錄'),
              ),
          ],
        ),
        body: LayoutBuilder(
          builder: (context, constraints) {
            // 極矮的鍵盤可視區讓按鈕一起捲動，保留欄位與提示的操作空間。
            final pinButton =
                !keyboardOpen &&
                (issue == null || issue.message.length <= 24) &&
                constraints.maxHeight >=
                    120 +
                        MediaQuery.textScalerOf(context).scale(
                          (_saveError == null && !_conflict ? 48.0 : 144.0) +
                              (issue == null ? 0 : 96),
                        );
            final padding = MediaQuery.paddingOf(context);
            final wide =
                !keyboardOpen &&
                constraints.maxWidth - padding.horizontal >= 960 &&
                constraints.maxHeight - padding.bottom >= 540 &&
                MediaQuery.textScalerOf(context).scale(16) <= 20;
            // 保持畫面外欄位的定位點，讓「前往」能直接捲到第一個缺項。
            Widget formBody({required List<Widget> children}) => PageBody(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: children,
                ),
              ],
            );
            final form = Column(
              children: [
                Expanded(
                  child: formBody(
                    children: [
                      SizedBox(key: _billSection),
                      _BillPanel(
                        controller: _amount,
                        focusNode: _billFocus,
                        readOnly: _saving,
                        error: amountError,
                        date: LedgerDateField(
                          key: const ValueKey('meal-day'),
                          label: '用餐日期',
                          date: _mealDay,
                          onChanged: _saving
                              ? null
                              : (date) => setState(
                                  () => _mealDay = DateUtils.dateOnly(date),
                                ),
                        ),
                        onChanged: (_) => _editCash(() => _editedAmount = true),
                      ),
                      if (original != null) ...[
                        const SizedBox(height: 8),
                        TextField(
                          key: const ValueKey('meal-title'),
                          controller: _title,
                          readOnly: _saving,
                          decoration: const InputDecoration(
                            labelText: '聚餐名稱（選填）',
                            helperText: '方便自己找紀錄，留空可清除。名稱不會放進分享文字。',
                            helperMaxLines: 4,
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ],
                      SizedBox(key: _attendanceSection),
                      TextFieldTapRegion(
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          children: [
                            const SectionTitle('這餐有哪些人？'),
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                '已選 ${attending.length} 人',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            if (original == null &&
                                !_usedLastAttendees &&
                                reusableIds.isNotEmpty)
                              TextButton(
                                onPressed: _saving
                                    ? null
                                    : () => _addAttendees(
                                        reusableIds,
                                        lastIds.length - reusableIds.length,
                                        fromLast: true,
                                      ),
                                child: const Text('帶入上次出席者'),
                              ),
                            if (original == null)
                              TextButton.icon(
                                onPressed: _saving ? null : _choosePreset,
                                icon: const Icon(Icons.groups_outlined),
                                label: const Text('常用組合'),
                              ),
                          ],
                        ),
                      ),
                      if (_attendanceNotice != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Semantics(
                            liveRegion: true,
                            child: Text(_attendanceNotice!),
                          ),
                        ),
                      _attendance(people, attending, savedPeople),
                      Wrap(
                        spacing: 4,
                        children: [
                          TextButton.icon(
                            key: const ValueKey('meal-add-guest'),
                            onPressed: _saving ? null : _addGuest,
                            icon: const Icon(Icons.person_add_alt_1_outlined),
                            label: const Text('只加入這餐'),
                          ),
                          TextButton(
                            key: const ValueKey('meal-add-friend'),
                            onPressed: _saving ? null : _addFriend,
                            child: const Text('新增常用朋友'),
                          ),
                        ],
                      ),
                      TextFieldTapRegion(
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 6,
                          children: [
                            SectionTitle('誰先付？', key: _payerSection),
                            if (_cash.payers.isNotEmpty &&
                                MediaQuery.textScalerOf(context).scale(16) <=
                                    20)
                              IconButton(
                                tooltip: '多人付與找零怎麼填？',
                                icon: const Icon(Icons.help_outline),
                                onPressed: _saving ? null : _showCashExample,
                              )
                            else
                              TextButton.icon(
                                onPressed: _saving ? null : _showCashExample,
                                icon: const Icon(Icons.help_outline),
                                label: const Text('多人付與找零怎麼填？'),
                              ),
                            if (_cash.payers.isNotEmpty)
                              TextButton.icon(
                                key: const ValueKey('meal-add-payer'),
                                onPressed: _saving || candidates.isEmpty
                                    ? null
                                    : () => setState(
                                        () => _pendingPayers = pending == null
                                            ? <String>{}
                                            : null,
                                      ),
                                icon: Icon(
                                  pending != null ? Icons.close : Icons.add,
                                ),
                                label: Text(pending != null ? '取消新增' : '新增付款人'),
                              ),
                          ],
                        ),
                      ),
                      if (attending.isEmpty)
                        const Text('先勾選出席的人，再選付款人。')
                      else ...[
                        // 保留所有金額欄與定位點，讓鍵盤收起時能直接捲到合計。
                        Card(
                          margin: EdgeInsets.zero,
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _CashPeople(
                                key: const ValueKey('meal-payers'),
                                onPaymentsDone: _showPaymentSummary,
                                rowKeys: _payerRows,
                                people: attending,
                                drafts: _cash.payers,
                                errors: paid.errors,
                                isChange: false,
                                bill: total,
                                saving: _saving,
                                onSelected: _selectPayer,
                                onReplace: candidates.isEmpty
                                    ? null
                                    : (id) => _replacePayer(id, candidates),
                                onAmount: (id, value) =>
                                    _editCash(() => _cash.payers[id] = value),
                              ),
                              if (total != null && _cash.payers.length > 1)
                                Container(
                                  key: _paymentSummary,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  color: theme.colorScheme.primaryContainer,
                                  child: Wrap(
                                    spacing: 8,
                                    runSpacing: 4,
                                    alignment: WrapAlignment.spaceBetween,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      LedgerAmount.detail(
                                        '帳單總額 ${Money.format(total)}',
                                      ),
                                      if (difference != null)
                                        LedgerAmount(
                                          '交給店家合計 ${Money.format(paid.sum)}',
                                        ),
                                      if (difference != null && difference < 0)
                                        Text(
                                          '還差 ${Money.format(-difference)}',
                                          style: TextStyle(
                                            color: theme.colorScheme.error,
                                          ),
                                        )
                                      else if (difference == 0)
                                        const Text('金額剛好，無須找零'),
                                      if (paid.errors.isNotEmpty)
                                        const Text('尚有付款金額未填妥。'),
                                    ],
                                  ),
                                ),
                              SizedBox(key: _payerSelection),
                              if (pending != null || _cash.payers.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: _payerChoices(candidates),
                                ),
                            ],
                          ),
                        ),
                        SizedBox(key: _changeSection),
                        _CashReveal(
                          key: const ValueKey('meal-change-reveal'),
                          child: showChange
                              ? Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Wrap(
                                      alignment: WrapAlignment.spaceBetween,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      spacing: 6,
                                      children: [
                                        const SectionTitle('誰拿了找零？'),
                                        _ChangeBadge(
                                          key: const ValueKey(
                                            'meal-change-due',
                                          ),
                                          due: changeDue,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    _CashPeople(
                                      people: attending,
                                      rowKeys: _changeRows,
                                      drafts: _cash.receivers,
                                      errors: change.errors,
                                      isChange: true,
                                      saving: _saving,
                                      onSelected: (id, yes) => _editCash(() {
                                        _billFocus.unfocus();
                                        WarmMotion.select();
                                        _cash.selectReceiver(id, yes);
                                      }),
                                      onAmount: (id, value) => _editCash(
                                        () => _cash.receivers[id] = value,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Wrap(
                                      spacing: 14,
                                      runSpacing: 4,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        for (final entry
                                            in change.amounts.entries)
                                          LedgerAmount.detail(
                                            '${attending[entry.key]}拿到 ${Money.format(entry.value)}',
                                          ),
                                        Semantics(
                                          liveRegion: true,
                                          child: Text(
                                            _cash.receivers.isEmpty
                                                ? '請勾選拿到找零的人，應分配 ${Money.format(changeDue)}。'
                                                : change.errors.isNotEmpty
                                                ? '尚有找零金額未填妥。'
                                                : unassigned < 0
                                                ? '找零多分了 ${Money.format(-unassigned)}。'
                                                : unassigned > 0
                                                ? '還有 ${Money.format(unassigned)} 找零要分配。'
                                                : '已分配找零 ${Money.format(changeDue)}。',
                                            style: TextStyle(
                                              color:
                                                  change.errors.isEmpty &&
                                                      unassigned == 0
                                                  ? theme
                                                        .colorScheme
                                                        .onSurfaceVariant
                                                  : theme.colorScheme.error,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                )
                              : null,
                        ),
                      ],
                      if (_payerWasRemoved)
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            '原付款人已取消出席，請重新選擇付款人。',
                            style: TextStyle(color: theme.colorScheme.error),
                          ),
                        ),
                      const SizedBox(height: 12),
                      if (!wide && preview != null)
                        ExpansionTile(
                          key: const ValueKey('meal-preview'),
                          title: const Text('預覽全桌分攤'),
                          children: [
                            MealBreakdown(meal: preview, insidePreview: true),
                          ],
                        ),
                      if (!pinButton) ...[const SizedBox(height: 12), submit],
                    ],
                  ),
                ),
                if (pinButton)
                  SafeArea(
                    top: false,
                    minimum: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 640),
                      child: SizedBox(width: double.infinity, child: submit),
                    ),
                  ),
              ],
            );
            // 單欄也保留相同的表單父節點，切換尺寸時維持焦點、游標與捲動位置。
            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1120),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(flex: 3, child: form),
                    if (wide) ...[
                      const VerticalDivider(width: 1),
                      Expanded(
                        flex: 2,
                        child: PrimaryScrollController.none(
                          child: PageBody(
                            key: const ValueKey('meal-side-preview'),
                            children: [
                              const SectionTitle('預覽全桌分攤'),
                              if (preview != null)
                                MealBreakdown(
                                  meal: preview,
                                  insidePreview: true,
                                )
                              else
                                const Text('填妥帳單、出席、付款與找零後，這裡會顯示每人分攤與轉帳建議。'),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ChangeBadge extends StatelessWidget {
  const _ChangeBadge({super.key, required this.due});

  final int due;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const TableArt(TablePicture.coins, width: 42, height: 36),
        const SizedBox(width: 4),
        Flexible(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: colors.tertiaryContainer,
              borderRadius: BorderRadius.circular(20),
            ),
            child: LedgerAmount(
              '找零 ${Money.format(due)}',
              color: colors.onTertiaryContainer,
            ),
          ),
        ),
      ],
    );
  }
}
