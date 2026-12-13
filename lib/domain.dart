import 'dart:collection';
import 'dart:math' as math;

part 'quick_meal.dart';
part 'meal_extras.dart';

enum SplitMethod { equal, exact, percent, weight }

class Member {
  const Member({
    required this.id,
    required this.name,
    required this.isSelf,
    required this.isActive,
    required this.createdAt,
    this.friendId,
  });

  final String id;
  final String name;
  final bool isSelf;
  final bool isActive;
  final DateTime createdAt;
  final String? friendId;
}

/// Bank accounts are strings so leading zeroes survive input, copy and storage.
String normalizeAccountNumber(String raw) {
  final digits = raw.replaceAll(RegExp(r'[\s-]'), '');
  if (!RegExp(r'^[0-9]{6,20}$').hasMatch(digits)) {
    throw const FormatException('收款帳號須為 6 至 20 位數字');
  }
  return digits;
}

class MemberDraft {
  const MemberDraft({
    required this.name,
    this.friendId,
    this.saveAsFriend = false,
    this.bankCode,
    this.accountNumber,
  });
  final String name;
  final String? friendId, bankCode, accountNumber;
  final bool saveAsFriend;
}

/// Only masked account information is included in the general app snapshot.
class SavedFriend {
  const SavedFriend({
    required this.id,
    required this.name,
    this.bankCode,
    this.lastFour,
    this.isArchived = false,
  });
  final String id, name;
  final bool isArchived;
  final String? bankCode, lastFour;
}

class BankAppChoice {
  const BankAppChoice({required this.id, required this.label});
  final String id, label;
}

class Expense {
  const Expense({
    required this.id,
    required this.title,
    required this.amount,
    required this.payerId,
    required this.method,
    required this.category,
    required this.spentAt,
    required this.note,
    required this.createdAt,
    required this.updatedAt,
    required this.shares,
    required this.inputs,
  });

  final String id;
  final String title;
  final int amount;
  final String payerId;
  final SplitMethod method;
  final String category;
  final DateTime spentAt;
  final String note;
  final DateTime createdAt;
  final DateTime updatedAt;
  final Map<String, int> shares;
  final Map<String, int> inputs;
}

class Repayment {
  const Repayment({
    required this.id,
    required this.fromId,
    required this.toId,
    required this.amount,
    required this.paidAt,
    required this.note,
    required this.createdAt,
  });

  final String id;
  final String fromId;
  final String toId;
  final int amount;
  final DateTime paidAt;
  final String note;
  final DateTime createdAt;
}

class Ledger {
  const Ledger({
    required this.id,
    required this.name,
    required this.category,
    required this.archived,
    required this.createdAt,
    required this.updatedAt,
    required this.members,
    required this.expenses,
    required this.repayments,
  });

  final String id;
  final String name;
  final String category;
  final bool archived;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<Member> members;
  final List<Expense> expenses;
  final List<Repayment> repayments;

  Member get self => members.singleWhere((member) => member.isSelf);
  Member member(String id) => members.firstWhere((member) => member.id == id);
  int get totalExpense => expenses.fold(0, (sum, item) => sum + item.amount);

  Map<String, int> get expenseByCategory {
    final totals = <String, int>{};
    for (final expense in expenses) {
      totals.update(
        expense.category,
        (v) => v + expense.amount,
        ifAbsent: () => expense.amount,
      );
    }
    return totals;
  }
}

enum AppAppearance { light, dark }

class AppData {
  AppData({
    required this.defaultName,
    required this.groups,
    this.appearance = AppAppearance.light,
    this.hasSeenExampleResult = false,
    this.friends = const [],
    this.bankApp,
    this.favoriteBankIds = const [],
    this.mealExtras = const MealExtras.empty(),
    Iterable<QuickMeal> quickMeals = const [],
  }) : _storedMeals = List.unmodifiable(quickMeals);
  final String defaultName;
  final AppAppearance appearance;
  final bool hasSeenExampleResult;
  final List<SavedFriend> friends;
  final BankAppChoice? bankApp;
  final List<String> favoriteBankIds;
  final MealExtras mealExtras;
  Map<String, AvatarChoice> get avatars => mealExtras.avatars;
  List<MealPreset> get mealPresets => mealExtras.presets;
  MealProgress progressFor(QuickMeal meal) =>
      MealProgress(meal, mealExtras.marks[meal.id] ?? const []);
  final List<Ledger> groups;
  // 保留本機寫入順序，兩筆時間戳相同時仍可區分先後。
  final List<QuickMeal> _storedMeals;
  late final List<QuickMeal> quickMeals = List.unmodifiable(
    _storedMeals.toList()..sort(QuickMeal.newestMealFirst),
  );

  List<SavedFriend> get activeFriends =>
      friends.where((friend) => !friend.isArchived).toList();

  // 帶入上次出席者依儲存次序。只有舊帳或匯入紀錄時沿用原建立次序。
  QuickMeal? get lastSavedMeal {
    QuickMeal? latest;
    for (final meal in _storedMeals) {
      final stamp = meal.savedAt, current = latest?.savedAt;
      if (latest == null ||
          (stamp != null && (current == null || !stamp.isBefore(current))) ||
          (stamp == null &&
              current == null &&
              QuickMeal._byCreation(meal, latest) < 0)) {
        latest = meal;
      }
    }
    return latest;
  }

  QuickMeal? recentDuplicate(QuickMeal draft, {DateTime? now}) {
    if (draft._hasGuest) return null;
    final end = now ?? DateTime.now();
    final start = end.subtract(const Duration(minutes: 5));
    QuickMeal? match;
    for (final meal in _storedMeals) {
      final stamp = meal.savedAt;
      if (stamp == null ||
          stamp.isBefore(start) ||
          stamp.isAfter(end) ||
          meal.id == draft.id ||
          meal._hasGuest ||
          meal.mealDate != draft.mealDate ||
          !draft._matchesCash(meal)) {
        continue;
      }
      if (match == null || !stamp.isBefore(match.savedAt!)) match = meal;
    }
    return match;
  }

  ({List<QuickMeal> meals, int monthTotal}) personalExpenses(
    DateTime asOf, {
    bool monthOnly = false,
  }) {
    final local = asOf.toLocal();
    final start = DateTime(local.year, local.month);
    final end = DateTime(local.year, local.month + 1);
    // 聚餐已依用餐日期由新到舊載入，記帳與取消都不改變順序。
    final meals = <QuickMeal>[];
    var monthTotal = 0;
    for (final meal in quickMeals) {
      if (!meal.recordedAsPersonalExpense) continue;
      final inMonth =
          !meal.mealDate.isBefore(start) && meal.mealDate.isBefore(end);
      if (inMonth) monthTotal += meal.selfShare;
      if (inMonth || !monthOnly) meals.add(meal);
    }
    return (meals: meals, monthTotal: monthTotal);
  }

  Map<String, String> get quickMealPeople {
    final sorted = activeFriends
      ..sort((a, b) {
        final byName = a.name.compareTo(b.name);
        return byName != 0 ? byName : a.id.compareTo(b.id);
      });
    final nameCounts = <String, int>{defaultName: 1};
    for (final friend in sorted) {
      nameCounts.update(friend.name, (n) => n + 1, ifAbsent: () => 1);
    }
    final labels = <String, String>{quickMealSelfId: defaultName};
    final nextNumber = <String, int>{};
    for (final friend in sorted) {
      var label = friend.name;
      if (nameCounts[label]! > 1) {
        var number = nextNumber[label] ?? 1;
        // 使用者也可能真的把朋友取名為「小林（朋友 1）」。
        do {
          label = '${friend.name}（朋友 ${number++}）';
        } while (nameCounts.containsKey(label));
        nextNumber[friend.name] = number;
      }
      labels[friend.id] = label;
    }
    return labels;
  }
}

class Transfer {
  const Transfer({
    required this.fromId,
    required this.toId,
    required this.amount,
  });

  final String fromId;
  final String toId;
  final int amount;
}

String shortDate(DateTime date) {
  final local = date.toLocal();
  return '${local.year}/${local.month.toString().padLeft(2, '0')}/${local.day.toString().padLeft(2, '0')}';
}

abstract final class Money {
  static const maxMinor = 9999999999;
  static final _decimal = RegExp(r'^([0-9]+)(?:\.([0-9]{1,2}))?$');

  // 驗證整筆輸入後才移除千分位，避免把錯誤逗號、多筆金額或文字拼成另一個數字。
  static final _twd = RegExp(
    r'^(?:NT\$[ \t]*)?((?:[0-9]+|[0-9]{1,3}(?:,[0-9]{3})+)(?:\.[0-9]{1,2})?)$',
    caseSensitive: false,
  );

  static int parseTwd(String value, {bool allowZero = false}) {
    final match = _twd.firstMatch(value.trim());
    if (match == null) {
      throw const FormatException(r'請輸入一筆台幣金額，例如 2,196 或 NT$2,196.50。');
    }
    return parse(match[1]!.replaceAll(',', ''), allowZero: allowZero);
  }

  static int parse(String value, {bool allowZero = false}) {
    final match = _decimal.firstMatch(value.trim());
    if (match == null) {
      throw const FormatException('請輸入非負金額，小數最多兩位。');
    }
    final whole = int.tryParse(match[1]!);
    if (whole == null || whole > maxMinor ~/ 100) {
      throw const FormatException(r'單筆金額最多為 NT$99,999,999.99。');
    }
    final fraction = (match[2] ?? '').padRight(2, '0');
    final minor = whole * 100 + int.parse(fraction);
    if (minor == 0 && !allowZero) {
      throw const FormatException('金額必須大於零。');
    }
    return minor;
  }

  static String _fraction(int absolute) {
    final cents = absolute % 100;
    return cents == 0 ? '' : '.${cents.toString().padLeft(2, '0')}';
  }

  static String input(int amount) {
    final absolute = amount.abs();
    return '${amount < 0 ? '-' : ''}${absolute ~/ 100}${_fraction(absolute)}';
  }

  static String format(int amount) {
    final absolute = amount.abs();
    final digits = (absolute ~/ 100).toString();
    final grouped = digits.replaceAllMapped(
      RegExp(r'[0-9](?=(?:[0-9]{3})+$)'),
      (match) => '${match[0]},',
    );
    return '${amount < 0 ? '-' : ''}NT\$$grouped${_fraction(absolute)}';
  }
}

abstract final class SplitService {
  // 群組平分的 inputs 只記有加點的成員及其金額。共同部分沿用原平分尾差規則。
  static Map<String, int> divideExpense(
    int amount,
    SplitMethod method,
    List<String> memberIds,
    Map<String, int> inputs,
  ) {
    if (method != SplitMethod.equal || inputs.isEmpty) {
      return divide(amount, method, memberIds, inputs);
    }
    final ids = _validateParticipants(amount, memberIds);
    if (!inputs.keys.every(ids.contains) ||
        inputs.values.any((n) => n <= 0 || n > Money.maxMinor)) {
      throw const FormatException('請為參與分攤的人填寫有效的加點金額。');
    }
    final shared = amount - inputs.values.fold<int>(0, (sum, n) => sum + n);
    if (shared < 0) {
      throw FormatException('個人加點超出帳單 ${Money.format(-shared)}，請調整金額。');
    }
    final base = shared == 0
        ? const <String, int>{}
        : divide(shared, SplitMethod.equal, memberIds, const {});
    return {for (final id in ids) id: (base[id] ?? 0) + (inputs[id] ?? 0)};
  }

  static Set<String> _validateParticipants(int amount, List<String> memberIds) {
    if (amount <= 0 || amount > Money.maxMinor) {
      throw const FormatException('消費金額超出可輸入範圍。');
    }
    if (memberIds.isEmpty) {
      throw const FormatException('請至少選擇一位參與者。');
    }
    final ids = memberIds.toSet();
    if (ids.length != memberIds.length || ids.any((id) => id.trim().isEmpty)) {
      throw const FormatException('參與者無效或重複。');
    }
    return ids;
  }

  static Map<String, int> divide(
    int amount,
    SplitMethod method,
    List<String> memberIds,
    Map<String, int> inputs,
  ) {
    final ids = _validateParticipants(amount, memberIds);
    if (method != SplitMethod.equal &&
        (inputs.length != ids.length || !ids.every(inputs.containsKey))) {
      throw const FormatException('請填寫每位參與者的分攤資料。');
    }

    if (method == SplitMethod.exact) {
      if (inputs.values.any((value) => value < 0 || value > Money.maxMinor)) {
        throw const FormatException('個人分攤金額超出可輸入範圍。');
      }
      final difference =
          amount - inputs.values.fold<int>(0, (sum, n) => sum + n);
      if (difference != 0) {
        final label = difference > 0 ? '尚差' : '超出';
        throw FormatException('分攤合計$label ${Money.format(difference.abs())}。');
      }
      return Map.of(inputs);
    }

    final weights = method == SplitMethod.equal
        ? {for (final id in ids) id: 1}
        : inputs;
    final denominator = weights.values.fold(0, (sum, n) => sum + n);
    if (method == SplitMethod.percent &&
        (denominator != 10000 ||
            weights.values.any((n) => n < 0 || n > 10000))) {
      throw const FormatException('各人百分比須介於 0 至 100%，且合計 100%。');
    }
    if (method == SplitMethod.weight &&
        weights.values.any((n) => n < 1 || n > 10000)) {
      throw const FormatException('每人的權重必須是 1 至 10000 的整數。');
    }

    final shares = <String, int>{};
    final remainders = <({String id, int remainder})>[];
    var left = amount;
    for (final entry in weights.entries) {
      final numerator = amount * entry.value;
      final whole = numerator ~/ denominator;
      shares[entry.key] = whole;
      left -= whole;
      remainders.add((id: entry.key, remainder: numerator % denominator));
    }
    remainders.sort((a, b) {
      final order = b.remainder.compareTo(a.remainder);
      return order == 0 ? a.id.compareTo(b.id) : order;
    });
    for (var i = 0; i < left; i++) {
      final id = remainders[i].id;
      shares[id] = shares[id]! + 1;
    }
    return shares;
  }
}

class MemberBalance {
  MemberBalance._();

  int _advanced = 0, _share = 0, _repaid = 0, _received = 0;
  int get advanced => _advanced;
  int get share => _share;
  int get repaid => _repaid;
  int get received => _received;
  int get net => advanced - share + repaid - received;
}

abstract final class BalanceService {
  // 畫面上的四項明細與結算共用同一份加總，包含已停用成員的歷史款項。
  static Map<String, MemberBalance> breakdown(Ledger group) {
    final result = {
      for (final member in group.members) member.id: MemberBalance._(),
    };
    MemberBalance member(String id) =>
        result[id] ?? (throw const FormatException('紀錄含有不屬於此群組的成員。'));
    for (final expense in group.expenses) {
      member(expense.payerId)._advanced += expense.amount;
      for (final share in expense.shares.entries) {
        member(share.key)._share += share.value;
      }
    }
    for (final payment in group.repayments) {
      member(payment.fromId)._repaid += payment.amount;
      member(payment.toId)._received += payment.amount;
    }
    return result;
  }

  static Map<String, int> balances(Ledger group) =>
      breakdown(group).map((id, detail) => MapEntry(id, detail.net));

  static ({int receivable, int payable, int net}) overview(
    Iterable<Ledger> groups,
  ) {
    var receivable = 0;
    var payable = 0;
    for (final group in groups) {
      final balance = balances(group)[group.self.id]!;
      if (balance > 0) {
        receivable += balance;
      } else {
        payable -= balance;
      }
    }
    return (
      receivable: receivable,
      payable: payable,
      net: receivable - payable,
    );
  }
}

typedef _Position = ({String id, int amount});

abstract final class SettlementService {
  static int _largestFirst(_Position a, _Position b) {
    final order = b.amount.compareTo(a.amount);
    return order == 0 ? a.id.compareTo(b.id) : order;
  }

  static List<Transfer> suggest(Map<String, int> balances) {
    if (balances.values.fold(0, (sum, n) => sum + n) != 0) {
      throw const FormatException('群組餘額合計必須為零。');
    }
    final creditors = SplayTreeSet<_Position>(_largestFirst);
    final debtors = SplayTreeSet<_Position>(_largestFirst);
    for (final entry in balances.entries) {
      if (entry.value > 0) {
        creditors.add((id: entry.key, amount: entry.value));
      } else if (entry.value < 0) {
        debtors.add((id: entry.key, amount: -entry.value));
      }
    }
    final transfers = <Transfer>[];
    while (debtors.isNotEmpty) {
      final debtor = debtors.first;
      final creditor = creditors.first;
      debtors.remove(debtor);
      creditors.remove(creditor);
      final amount = math.min(debtor.amount, creditor.amount);
      transfers.add(
        Transfer(fromId: debtor.id, toId: creditor.id, amount: amount),
      );
      if (debtor.amount > amount) {
        debtors.add((id: debtor.id, amount: debtor.amount - amount));
      }
      if (creditor.amount > amount) {
        creditors.add((id: creditor.id, amount: creditor.amount - amount));
      }
    }
    return transfers;
  }
}
