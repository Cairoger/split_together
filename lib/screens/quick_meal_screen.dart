import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart' show DatabaseException;

import '../data/repository.dart';
import '../domain.dart';
import '../state.dart';
import '../ui.dart';
import 'expense_screens.dart' show LedgerDateField;
import 'friends_screen.dart' show confirmFriendName;
import 'group_screens.dart' show editName;
import 'quick_meal_result_screen.dart';
import 'quick_meal_changes.dart';

part 'quick_meal_cash.dart';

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
  String? _lastAttendeesNotice;
  bool _payerWasRemoved = false;
  bool _addingPayer = false;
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

  void _addLastAttendees(List<String> ids, int skipped) {
    if (_saving || _usedLastAttendees) return;
    _billFocus.unfocus();
    setState(() {
      final before = _attendees.length;
      _attendees.addAll(ids);
      final added = _attendees.length - before;
      final note = skipped == 0 ? '' : '略過 $skipped 位，可手動補上。';
      _usedLastAttendees = true;
      _lastAttendeesNotice = '已新增 $added 位出席者。$note';
      _saveError = null;
    });
  }

  void _selectAttendee(String id, bool selected) {
    _billFocus.unfocus();
    setState(() {
      _lastAttendeesNotice = null;
      if (selected) {
        _attendees.add(id);
      } else {
        _attendees.remove(id);
        _cash.selectReceiver(id, false);
        _addingPayer = false;
        if (_cash.payers.containsKey(id)) {
          _cash.selectPayer(id, false);
          _payerWasRemoved = _cash.payers.isEmpty;
          _cash.clearUnneededChange(_amount.text);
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
    _billFocus.unfocus();
    _editCash(() {
      _cash.selectPayer(id, selected);
      _addingPayer = false;
      _payerWasRemoved = false;
    });
  }

  Widget _payerChoices(Map<String, String> candidates) {
    final firstPayer = _cash.payers.isEmpty;
    return TextFieldTapRegion(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (firstPayer)
            const Text('選一位就會帶入全額，也可以再新增付款人。')
          else
            TextButton.icon(
              key: const ValueKey('meal-add-payer'),
              onPressed: _saving || candidates.isEmpty
                  ? null
                  : () => setState(() => _addingPayer = !_addingPayer),
              icon: Icon(_addingPayer ? Icons.close : Icons.add),
              label: Text(_addingPayer ? '取消新增' : '新增付款人'),
            ),
          if (firstPayer || _addingPayer)
            for (final person in candidates.entries)
              CheckboxListTile(
                key: ValueKey('meal-payer-${person.key}'),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                title: _CashName(person.value),
                value: false,
                onChanged: _saving
                    ? null
                    : (_) => _selectPayer(person.key, true),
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
              title: _CashName(person.value),
              onTap: () => Navigator.pop(sheet, person.key),
            ),
        ],
      ),
    );
    if (!mounted || replacement == null) return;
    _editCash(() {
      final draft = _cash.payers.remove(id)!;
      _cash.payers[replacement] = draft;
      _addingPayer = false;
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
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final person in entries)
          FilterChip(
            key: ValueKey('meal-attendee-${person.key}'),
            showCheckmark: false,
            padding: EdgeInsets.zero,
            labelPadding: EdgeInsets.zero,
            // FilterChip 預設只顯示一行。把留白與圖示放進標籤，
            // 讓量測高度時就能依實際可用寬度換行。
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
                      _MealAvatar(person.value),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          person.value,
                          semanticsLabel: selected
                              ? '移除出席者${person.value}'
                              : '加入出席者${person.value}',
                        ),
                      ),
                      if (selected) ...[
                        const SizedBox(width: 6),
                        const Icon(Icons.close, size: 18),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            materialTapTargetSize: MaterialTapTargetSize.padded,
            selected: selected,
            onSelected: _saving
                ? null
                : (yes) => _selectAttendee(person.key, yes),
          ),
      ],
    );

    return TextFieldTapRegion(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            child: Text('已選 ${attending.length} 人', style: style),
          ),
          if (attending.isNotEmpty) names(attending.entries, selected: true),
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
      setState(() {
        _lastAttendeesNotice = null;
        for (final name in names) {
          String id;
          do {
            id = quickMealGuestId(_draftId, _nextGuestNumber++);
          } while (widget.originalMeal?.people.containsKey(id) ?? false);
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
          Text(r'選自己先付，再點「新增付款人」選阿明。你交 NT$600，阿明交 NT$1,600，合計 NT$2,200。'),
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
          '最近 5 分鐘內有一餐的出席者、總額、交付及找零都相同。查看原紀錄後，這份草稿會保留。',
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
        MaterialPageRoute(builder: (_) => QuickMealResultScreen(meal: meal)),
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
    final missing = [
      if (total == null) '有效的帳單總額',
      if (attending.length < 2) '至少兩位出席者',
      if (_cash.payers.isEmpty) '至少一位付款人',
    ];
    final original = widget.originalMeal;
    QuickMeal? preview;
    if (missing.isEmpty &&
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
              total: total!,
              payments: paid.amounts,
              changeReceived: change.amounts,
              people: attending,
            )
          : original.edited(
              mealDate: _mealDay,
              title: _title.text.trim(),
              total: total!,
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
        FilledButton(
          key: const ValueKey('meal-save'),
          onPressed: _saving
              ? null
              : _conflict
              ? () => _leave(dirty: dirty, viewLatest: true)
              : preview == null
              ? null
              : () => _save(preview!),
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
              TextButton(
                onPressed: _saving
                    ? null
                    : () => openPage<void>(
                        context,
                        const QuickMealHistoryScreen(),
                      ),
                child: const Text('聚餐紀錄'),
              ),
          ],
        ),
        body: LayoutBuilder(
          builder: (context, constraints) {
            // 極矮的鍵盤可視區讓按鈕一起捲動，保留欄位與提示的操作空間。
            final pinButton =
                !keyboardOpen &&
                constraints.maxHeight >=
                    120 +
                        MediaQuery.textScalerOf(context)
                            .scale(_saveError == null && !_conflict ? 48 : 144);
            final padding = MediaQuery.paddingOf(context);
            final wide =
                !keyboardOpen &&
                constraints.maxWidth - padding.horizontal >= 960 &&
                constraints.maxHeight - padding.bottom >= 540 &&
                MediaQuery.textScalerOf(context).scale(16) <= 20;
            final form = Column(
              children: [
                Expanded(
                  child: PageBody(
                    children: [
                      TextField(
                        key: const ValueKey('meal-amount'),
                        controller: _amount,
                        focusNode: _billFocus,
                        maxLines: null,
                        readOnly: _saving,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        textInputAction: TextInputAction.done,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                        decoration: InputDecoration(
                          labelText: '帳單總額',
                          floatingLabelBehavior: FloatingLabelBehavior.always,
                          hintText: '0',
                          prefixText:
                              _amount.text.trimLeft().toUpperCase().startsWith(
                                r'NT$',
                              )
                              ? null
                              : r'NT$ ',
                          errorText: amountError,
                          errorMaxLines: 3,
                        ),
                        onChanged: (_) => _editCash(() => _editedAmount = true),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: LedgerDateField(
                          key: const ValueKey('meal-day'),
                          label: '用餐日期',
                          date: _mealDay,
                          onChanged: _saving
                              ? null
                              : (date) => setState(
                                  () => _mealDay = DateUtils.dateOnly(date),
                                ),
                        ),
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
                      TextFieldTapRegion(
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          children: [
                            const SectionTitle('這餐有哪些人？'),
                            if (original == null &&
                                !_usedLastAttendees &&
                                reusableIds.isNotEmpty)
                              TextButton(
                                onPressed: _saving
                                    ? null
                                    : () => _addLastAttendees(
                                        reusableIds,
                                        lastIds.length - reusableIds.length,
                                      ),
                                child: const Text('帶入上次出席者'),
                              ),
                          ],
                        ),
                      ),
                      if (_lastAttendeesNotice != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Semantics(
                            liveRegion: true,
                            child: Text(_lastAttendeesNotice!),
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
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        children: [
                          const SectionTitle('誰先付？'),
                          TextButton.icon(
                            onPressed: _saving ? null : _showCashExample,
                            icon: const Icon(Icons.help_outline),
                            label: const Text('多人付與找零怎麼填？'),
                          ),
                        ],
                      ),
                      if (attending.isEmpty)
                        const Text('先勾選出席的人，再選付款人。')
                      else ...[
                        // 合計與付款欄一起建立，鍵盤收起時即使合計原本在畫面外也能捲到。
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _CashPeople(
                              key: const ValueKey('meal-payers'),
                              onPaymentsDone: _showPaymentSummary,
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
                            _payerChoices(candidates),
                            if (total != null && _cash.payers.length > 1)
                              Card(
                                key: _paymentSummary,
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        spacing: 20,
                                        runSpacing: 4,
                                        children: [
                                          LedgerAmount.detail(
                                            '帳單總額 ${Money.format(total)}',
                                          ),
                                          if (difference != null)
                                            LedgerAmount(
                                              '交給店家合計 ${Money.format(paid.sum)}',
                                            ),
                                        ],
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
                                      _CashReveal(
                                        key: const ValueKey('meal-change-due'),
                                        child: showChange
                                            ? LedgerAmount(
                                                '找零 ${Money.format(changeDue)}',
                                                color:
                                                    theme.colorScheme.primary,
                                              )
                                            : null,
                                      ),
                                      if (paid.errors.isNotEmpty)
                                        const Text('尚有付款金額未填妥。'),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                        _CashReveal(
                          key: const ValueKey('meal-change-reveal'),
                          child: showChange
                              ? Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    const SectionTitle('誰拿了找零？'),
                                    _CashPeople(
                                      people: attending,
                                      drafts: _cash.receivers,
                                      errors: change.errors,
                                      isChange: true,
                                      saving: _saving,
                                      onSelected: (id, yes) => _editCash(() {
                                        _billFocus.unfocus();
                                        _cash.selectReceiver(id, yes);
                                      }),
                                      onAmount: (id, value) => _editCash(
                                        () => _cash.receivers[id] = value,
                                      ),
                                    ),
                                    for (final entry in change.amounts.entries)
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
                                      ),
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
                      if (missing.isNotEmpty)
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            '還需要${missing.join('、')}。',
                            key: const ValueKey('meal-missing'),
                          ),
                        ),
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
