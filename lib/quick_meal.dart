part of 'domain.dart';

// 常用朋友以 32 位十六進位 ID 儲存，自己的身分不依賴顯示名稱。
const quickMealSelfId = '@self';

String quickMealGuestId(String mealId, int number) => '@guest:$mealId:$number';

final _guestNumber = RegExp(r'^[1-9][0-9]*$');

class QuickMeal {
  factory QuickMeal({
    required String id,
    required DateTime createdAt,
    required int total,
    String? payerId,
    Map<String, int>? payments,
    Map<String, int> changeReceived = const {},
    required Map<String, String> people,
  }) => QuickMeal.recorded(
    id: id,
    createdAt: createdAt,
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
    required this.total,
    String? payerId,
    Map<String, int>? payments,
    Map<String, int> changeReceived = const {},
    required Map<String, String> people,
    required Map<String, int> shares,
    this.recordedAsPersonalExpense = false,
  }) : createdAt = createdAt.toUtc(),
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
    return QuickMeal.recorded(
      id: id,
      createdAt: createdAt,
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
      '${shortDate(createdAt)} 聚餐分帳',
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

  String _cashDetails(Map<String, int> amounts) => [
    for (final id in people.keys.where(amounts.containsKey))
      '${people[id]} ${Money.format(amounts[id]!)}',
  ].join('、');

  bool hasSameSettlement(QuickMeal other) {
    if (transfers.length != other.transfers.length) return false;
    for (var i = 0; i < transfers.length; i++) {
      final a = transfers[i];
      final b = other.transfers[i];
      if (a.fromId != b.fromId || a.toId != b.toId || a.amount != b.amount) {
        return false;
      }
    }
    return true;
  }

  // 個人記帳是獨立操作。核對聚餐本身時比較同一份出席、分攤與現金明細。
  bool sameContents(QuickMeal other) =>
      id == other.id &&
      total == other.total &&
      createdAt.isAtSameMomentAs(other.createdAt) &&
      people.length == other.people.length &&
      people.keys.every(
        (id) =>
            people[id] == other.people[id] &&
            shares[id] == other.shares[id] &&
            payments[id] == other.payments[id] &&
            changeReceived[id] == other.changeReceived[id],
      );

  void verifyRetry(QuickMeal other) {
    if (!sameContents(other)) {
      throw const FormatException('此聚餐已儲存，請從紀錄查看');
    }
  }
}
