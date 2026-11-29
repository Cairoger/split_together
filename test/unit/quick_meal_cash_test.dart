import 'package:flutter_test/flutter_test.dart';
import 'package:split_together/domain.dart';

const people = {'A': '阿安', 'B': '小柏', 'C': '小辰', 'D': '小冬'};
final date = DateTime(2026, 11, 29, 18);

QuickMeal dinner({
  Map<String, int> payments = const {'A': 60000, 'B': 160000},
  Map<String, int> change = const {'B': 400},
  int total = 219600,
}) => QuickMeal(
  id: 'dinner',
  createdAt: date,
  total: total,
  people: people,
  payments: payments,
  changeReceived: change,
);

void main() {
  for (final (change, expected) in <(Map<String, int>, List<int>)>[
    ({'B': 400}, [5100, 104700, -54900, -54900]),
    ({'A': 400}, [4700, 105100, -54900, -54900]),
    ({'A': 200, 'B': 200}, [4900, 104900, -54900, -54900]),
    ({'C': 400}, [5100, 105100, -55300, -54900]),
  ]) {
    test('四人帳單 2196，找零分配 $change，結清後每人實付 549', () {
      final meal = dinner(change: change);
      expect(meal.shares.values, everyElement(54900));
      expect(meal.balances.values.toList(), expected);
      final paid = {for (final id in people.keys) id: meal.netPaidBy(id)};
      if (change.containsKey('C')) expect(paid['C'], -400);
      for (final t in meal.transfers) {
        expect(t.amount, greaterThan(0));
        expect(t.fromId, isNot(t.toId));
        paid[t.fromId] = paid[t.fromId]! + t.amount;
        paid[t.toId] = paid[t.toId]! - t.amount;
        expect(
          meal.shareText,
          contains(
            '${people[t.fromId]} → ${people[t.toId]}　${Money.format(t.amount)}',
          ),
        );
      }
      expect(paid, meal.shares);
    });
  }

  test('找零按分計算；多人交付剛好時沒有找零，各人的分攤與付款選擇無關', () {
    final tiny = dinner(total: 5, payments: {'C': 1, 'B': 5}, change: {'D': 1});
    expect(tiny.shares, {'A': 2, 'B': 1, 'C': 1, 'D': 1});
    expect(tiny.balances, {'A': -2, 'B': 4, 'C': 0, 'D': -2});
    final even = dinner(
      total: 5,
      payments: {'A': 2, 'B': 1, 'C': 1, 'D': 1},
      change: {},
    );
    expect(even.shares, tiny.shares);
    expect(even.transfers, isEmpty);
    expect(even.shareText, contains('本次無須轉帳'));
  });

  test('分享沿用快照的出席順序；重送會核對交付和找零的個別金額', () {
    final paid = {'B': 160000, 'A': 60000};
    final refund = {'B': 200, 'A': 200};
    final meal = dinner(payments: paid, change: refund);
    final same = dinner(change: {'A': 200, 'B': 200});
    paid.clear();
    refund.clear();
    expect(meal.shareText, same.shareText);
    expect(meal.shareText, contains(r'付款人：阿安 NT$600、小柏 NT$1,600'));
    expect(meal.shareText, contains(r'找零：阿安 NT$2、小柏 NT$2'));
    meal.verifyRetry(same);
    // 即使每人實墊一樣，現金交付明細仍是不同的紀錄。
    final other = dinner(payments: {'B': 159800, 'A': 59800}, change: {});
    expect(other.balances, meal.balances);
    expect(() => meal.verifyRetry(other), throwsFormatException);
    expect(() => meal.payments.clear(), throwsUnsupportedError);
    expect(() => meal.changeReceived.clear(), throwsUnsupportedError);
  });

  test('拒絕缺少或無效的付款、交付不足、出席者以外的找零與不相符的找零合計', () {
    for (final invalid in [
      () => dinner(payments: {}),
      () => dinner(payments: {'E': 160000, 'A': 60000}),
      () => dinner(payments: {'A': 220000, 'B': 0}),
      () => dinner(payments: {'A': -1000, 'B': 221000}),
      () => dinner(payments: {'A': 1000, 'B': 1000}, change: {}),
      () => dinner(change: {}),
      () => dinner(change: {'B': 399}),
      () => dinner(change: {'B': 401}),
      () => dinner(change: {'E': 400}),
      () => dinner(change: {'A': -100, 'B': 500}),
      () => dinner(payments: {'A': 220000}, change: {'A': 400}),
    ]) {
      expect(invalid, throwsFormatException);
    }
  });

  test('單人承接舊付款人欄位；記入個人支出保持本人的分攤和找零明細', () {
    final meal = QuickMeal(
      id: 'self',
      createdAt: date,
      total: 219600,
      people: {quickMealSelfId: '我', 'A': '阿安', 'B': '小柏', 'C': '小辰'},
      payments: {'A': 60000, 'B': 160000},
      changeReceived: {quickMealSelfId: 400},
    );
    final recorded = meal.withPersonalExpenseRecorded(true);
    expect(recorded.balances[quickMealSelfId], -55300);
    expect(recorded.selfShare, 54900);
    expect(recorded.shareText, meal.shareText);
    expect(recorded.payments, meal.payments);
    expect(recorded.changeReceived, meal.changeReceived);

    final single = QuickMeal(
      id: 'old',
      createdAt: date,
      total: 219600,
      payerId: 'B',
      people: people,
    );
    expect(single.payments, {'B': 219600});
    expect(single.changeReceived, isEmpty);
    expect(single.shareText, contains('付款人：小柏\n\n'));
  });
}
