part of 'domain.dart';

// 常用朋友以 32 位十六進位 ID 儲存，自己的身分不依賴顯示名稱。
const quickMealSelfId = '@self';

String quickMealGuestId(String mealId, int number) => '@guest:$mealId:$number';

final _guestNumber = RegExp(r'^[1-9][0-9]*$');

class QuickMeal {
  factory QuickMeal({
    required String id,
    required DateTime createdAt,
    DateTime? mealDate,
    String? title,
    required int total,
    String? payerId,
    Map<String, int>? payments,
    Map<String, int> changeReceived = const {},
    required Map<String, String> people,
  }) => QuickMeal.recorded(
    id: id,
    createdAt: createdAt,
    mealDate: mealDate,
    title: title,
    total: total,
    payerId: payerId,
    payments: payments,
    changeReceived: changeReceived,
    people: people,
    shares: SplitService.divide(
      total,
      SplitMethod.equal,
      people.keys.toList(),
      const {},
    ),
  );

  // 歷史紀錄保留確認當時的姓名與分攤結果，不以目前的名單重新計算。
  QuickMeal.recorded({
    required this.id,
    required DateTime createdAt,
    DateTime? mealDate,
    DateTime? savedAt,
    String? title,
    required this.total,
    String? payerId,
    Map<String, int>? payments,
    Map<String, int> changeReceived = const {},
    required Map<String, String> people,
    required Map<String, int> shares,
    this.recordedAsPersonalExpense = false,
  }) : createdAt = createdAt.toUtc(),
       explicitMealDate = mealDate == null ? null : _calendarDay(mealDate),
       savedAt = savedAt?.toUtc(),
       title = title?.trim() ?? '',
       people = Map.unmodifiable(people),
       shares = Map.unmodifiable(shares),
       payments = Map.unmodifiable(payments ?? {?payerId: total}),
       changeReceived = Map.unmodifiable(changeReceived) {
    if (id.trim().isEmpty) throw const FormatException('缺少聚餐紀錄編號');
    if (people.length < 2) throw const FormatException('請至少選兩位出席者');
    if (people.entries.any(
      (p) => p.key.trim().isEmpty || p.value.trim().isEmpty,
    )) {
      throw const FormatException('出席者資料不完整');
    }
    if (total <= 0 ||
        total > Money.maxMinor ||
        shares.length != people.length ||
        !people.keys.every(shares.containsKey) ||
        shares.values.any(
          (n) =>
              n < total ~/ people.length ||
              n > (total + people.length - 1) ~/ people.length,
        ) ||
        shares.values.fold(0, (a, b) => a + b) != total) {
      throw const FormatException('分攤金額與聚餐帳單不符');
    }
    if (recordedAsPersonalExpense && selfShare <= 0) {
      throw const FormatException('這餐沒有可記入的本人分攤金額');
    }
    if (payerId != null && payments != null) {
      throw const FormatException('付款人資料重複');
    }
    _validateCash();
  }

  final String id;
  final DateTime createdAt;
  // 手選日期是日曆上的一天。舊帳沒有此欄，維持依建立時間換算本地日期。
  final DateTime? explicitMealDate;
  final String title;
  final DateTime? savedAt; // 僅本機首次寫入時設定，舊帳與匯入資料留空。
  DateTime get mealDate =>
      explicitMealDate ?? _calendarDay(createdAt.toLocal());
  String get displayTitle => title.isEmpty ? '快速聚餐' : title;

  static DateTime _calendarDay(DateTime d) => DateTime(d.year, d.month, d.day);

  String? get mealDateKey =>
      explicitMealDate?.toIso8601String().split('T').first;

  static DateTime? parseMealDate(Object? key) {
    if (key == null) return null;
    if (key is String) {
      final date = DateTime.tryParse(key);
      if (date != null && date.toIso8601String().split('T').first == key) {
        return date;
      }
    }
    throw const FormatException('用餐日期無效。');
  }

  static int _byCreation(QuickMeal a, QuickMeal b) {
    final order = b.createdAt.compareTo(a.createdAt);
    return order != 0 ? order : b.id.compareTo(a.id);
  }

  static int newestMealFirst(QuickMeal a, QuickMeal b) {
    final order = b.mealDate.compareTo(a.mealDate);
    return order != 0 ? order : _byCreation(a, b);
  }

  bool get _hasGuest => people.keys.any(
    (person) => person != quickMealSelfId && !needsSavedFriend(person),
  );

  bool _matchesCash(QuickMeal other) =>
      total == other.total &&
      people.length == other.people.length &&
      people.keys.every(
        (id) =>
            other.people.containsKey(id) &&
            payments[id] == other.payments[id] &&
            changeReceived[id] == other.changeReceived[id],
      );
  final int total;
  final Map<String, String> people;
  final Map<String, int> shares;
  final Map<String, int> payments;
  final Map<String, int> changeReceived;
  final bool recordedAsPersonalExpense;

  int get selfShare => shares[quickMealSelfId] ?? 0;

  // 單一付款人的舊紀錄可繼續透過 payerId 讀取。
  String? get payerId => payments.length == 1 ? payments.keys.single : null;
  String get payerNames => people.keys
      .where(payments.containsKey)
      .map((id) => people[id]!)
      .join('、');

  void _validateCash() {
    if (payments.isEmpty ||
        !payments.keys.every(people.containsKey) ||
        payments.values.any((v) => v <= 0 || v > Money.maxMinor)) {
      throw const FormatException('請選擇出席的付款人並填寫有效交付金額');
    }
    if (payments.length == 1 && payments.values.single != total) {
      throw const FormatException('只有一位付款人時，交付金額為帳單全額');
    }
    if (!changeReceived.keys.every(people.containsKey) ||
        changeReceived.values.any((v) => v <= 0)) {
      throw const FormatException('請選擇出席的找零領取人並填寫有效金額');
    }
    final due = payments.values.fold(0, (sum, n) => sum + n) - total;
    if (due < 0) throw const FormatException('交付總額不足');
    var remaining = due;
    for (final amount in changeReceived.values) {
      if (amount > remaining) throw const FormatException('分配的找零超過應找金額');
      remaining -= amount;
    }
    if (remaining != 0) throw const FormatException('找零尚未分配完畢');
  }

  QuickMeal edited({
    DateTime? mealDate,
    String? title,
    required int total,
    required Map<String, String> people,
    required Map<String, int> payments,
    required Map<String, int> changeReceived,
  }) {
    final attendees = {
      for (final person in this.people.entries)
        if (people.containsKey(person.key)) person.key: person.value,
      for (final person in people.entries)
        if (!this.people.containsKey(person.key)) person.key: person.value,
    };
    // 舊備份的尾差可能分給另一位出席者。只有分攤條件改變才重算。
    final keepShares =
        total == this.total &&
        people.length == this.people.length &&
        people.keys.every(this.people.containsKey);
    final updatedShares = keepShares
        ? shares
        : SplitService.divide(
            total,
            SplitMethod.equal,
            attendees.keys.toList(),
            const {},
          );
    return QuickMeal.recorded(
      id: id,
      createdAt: createdAt,
      mealDate: mealDate == null || _calendarDay(mealDate) == this.mealDate
          ? explicitMealDate
          : mealDate,
      title: title ?? this.title,
      savedAt: savedAt,
      total: total,
      people: attendees,
      payments: payments,
      changeReceived: changeReceived,
      shares: updatedShares,
      recordedAsPersonalExpense:
          recordedAsPersonalExpense &&
          (updatedShares[quickMealSelfId] ?? 0) > 0,
    );
  }

  QuickMeal withPersonalExpenseRecorded(bool recorded) {
    if (recorded == recordedAsPersonalExpense) return this;
    return _withStatus(recorded, savedAt);
  }

  QuickMeal firstSavedNow() => _withStatus(false, DateTime.now().toUtc());

  QuickMeal _withStatus(bool recorded, DateTime? stamp) {
    return QuickMeal.recorded(
      id: id,
      createdAt: createdAt,
      mealDate: explicitMealDate,
      title: title,
      savedAt: stamp,
      total: total,
      payments: payments,
      changeReceived: changeReceived,
      people: people,
      shares: shares,
      recordedAsPersonalExpense: recorded,
    );
  }

  // 臨時參與者只屬於當餐；其他餐的編號不能當作這餐的臨時出席者。
  bool needsSavedFriend(String personId) {
    if (personId == quickMealSelfId) return false;
    final prefix = '@guest:$id:';
    return !personId.startsWith(prefix) ||
        !_guestNumber.hasMatch(personId.substring(prefix.length));
  }

  int netPaidBy(String personId) =>
      (payments[personId] ?? 0) - (changeReceived[personId] ?? 0);

  late final Map<String, int> balances = Map.unmodifiable({
    for (final share in shares.entries)
      share.key: netPaidBy(share.key) - share.value,
  });

  late final List<Transfer> transfers = List.unmodifiable(
    SettlementService.suggest(balances),
  );

  String get shareText {
    final settlements = transfers;
    final firstShare = shares.values.first;
    final equalShares = shares.values.every((amount) => amount == firstShare);
    final perPerson = equalShares ? '（每人 ${Money.format(firstShare)}）' : '';
    return [
      '${shortDate(mealDate)} 聚餐分帳',
      '總額 ${Money.format(total)}｜${people.length} 人平分$perPerson',
      if (payments.length == 1)
        '付款人：$payerNames'
      else
        '付款人：${_cashDetails(payments)}',
      if (changeReceived.isNotEmpty) '找零：${_cashDetails(changeReceived)}',
      '',
      for (final t in settlements)
        '${people[t.fromId]} → ${people[t.toId]}　${Money.format(t.amount)}',
      if (settlements.isEmpty) '本次無須轉帳',
    ].join('\n');
  }

  // 畫面與分享都依這餐已保存的份額、實墊和結算結果說明。
  String paymentExplanation(String id) {
    final paid = payments[id] ?? 0;
    final change = changeReceived[id] ?? 0;
    final balance = balances[id]!;
    final position = balance == 0
        ? '不用轉帳'
        : '${balance > 0 ? '應收' : '應付'} ${Money.format(balance.abs())}';
    if (change == 0) return '已付 ${Money.format(paid)} · $position';
    if (paid == 0) {
      return '自己的餐費 ${Money.format(shares[id]!)}，加上拿到的找零 ${Money.format(change)}，共需補 ${Money.format(balance.abs())}';
    }
    final net = netPaidBy(id);
    final effect = net < 0
        ? '比先付多拿了 ${Money.format(-net)}'
        : '實際墊付 ${Money.format(net)}';
    return '先付 ${Money.format(paid)}，拿到找零 ${Money.format(change)}，$effect，$position';
  }

  String get detailedShareText => [
    shareText,
    '',
    '計算說明',
    for (final id in people.keys)
      if (!payments.containsKey(id) && (changeReceived[id] ?? 0) > 0)
        '${people[id]}｜未先付，${paymentExplanation(id)}'
      else
        '${people[id]}｜分攤 ${Money.format(shares[id]!)}，${paymentExplanation(id)}',
  ].join('\n');

  String _cashDetails(Map<String, int> amounts) => [
    for (final id in people.keys.where(amounts.containsKey))
      '${people[id]} ${Money.format(amounts[id]!)}',
  ].join('、');

  // 建議的順序可能改變，同一對付款人與收款人才是同一筆建議。
  Map<(String, String), int> get suggestedAmounts {
    final amounts = <(String, String), int>{};
    for (final t in transfers) {
      final pair = (t.fromId, t.toId);
      amounts[pair] = (amounts[pair] ?? 0) + t.amount;
    }
    return amounts;
  }

  bool hasSameSettlement(QuickMeal other) {
    final before = suggestedAmounts, after = other.suggestedAmounts;
    return before.length == after.length &&
        before.entries.every((e) => after[e.key] == e.value);
  }

  // 個人記帳是獨立操作。核對聚餐本身時比較同一份出席、分攤與現金明細。
  bool sameContents(QuickMeal other) =>
      id == other.id &&
      title == other.title &&
      mealDate == other.mealDate &&
      createdAt.isAtSameMomentAs(other.createdAt) &&
      _matchesCash(other) &&
      people.keys.every(
        (id) =>
            people[id] == other.people[id] && shares[id] == other.shares[id],
      );

  void verifyRetry(QuickMeal other) {
    if (!sameContents(other)) {
      throw const FormatException('此聚餐已儲存，請從紀錄查看');
    }
  }
}
