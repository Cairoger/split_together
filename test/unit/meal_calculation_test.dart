import 'package:flutter_test/flutter_test.dart';
import 'package:split_together/domain.dart';
import 'package:split_together/meal_calculation.dart';

final date = DateTime(2026, 11, 30);

MealCalculation verify(QuickMeal meal) {
  final originalBalances = Map.of(meal.balances);
  final originalShares = Map.of(meal.shares);
  final originalTransfers = List.of(meal.transfers);
  final originalShareText = meal.shareText;

  final result = MealCalculation(meal);
  expect(
    result.steps.map((step) => step.transfer),
    orderedEquals(originalTransfers),
  );
  expect(result.people.keys, unorderedEquals(meal.people.keys));
  var total = 0;
  for (final entry in result.people.entries) {
    expect(entry.value.remaining, 0);
    expect(entry.value.burden, originalShares[entry.key]);
    total += entry.value.burden;
  }
  expect(total, meal.total);
  expect(meal.balances, originalBalances);
  expect(meal.shares, originalShares);
  expect(meal.transfers, originalTransfers);
  expect(meal.shareText, originalShareText);
  return result;
}

void main() {
  test('本人未出席，倫依序轉給猴子及己銘，第一筆後還差 25 元', () {
    final meal = QuickMeal(
      id: 'dinner',
      createdAt: date,
      total: 91500,
      people: const {'a': '猴子', 'b': '己銘', 'c': '倫'},
      payments: const {'a': 45000, 'b': 33000, 'c': 13500},
    );
    final result = verify(meal);
    expect(result.people, isNot(contains(quickMealSelfId)));
    expect(
      result.steps.map(
        (s) => (
          s.transfer.fromId,
          s.transfer.toId,
          s.transfer.amount,
          s.dueBefore,
          s.receivableBefore,
          s.dueAfter,
          s.receivableAfter,
        ),
      ),
      [
        ('c', 'a', 14500, 17000, 14500, 2500, 0),
        ('c', 'b', 2500, 2500, 2500, 0, 0),
      ],
    );
    expect(result.people['c']!.sent, [14500, 2500]);
    expect(result.people['a']!.received, [14500]);
    expect(result.people['b']!.received, [2500]);
    expect(() => result.people['c']!.sent.clear(), throwsUnsupportedError);
    expect(() => result.steps.clear(), throwsUnsupportedError);
    expect(() => result.people.clear(), throwsUnsupportedError);
  });

  test('兩人先付，B 收回找零後分兩筆收款，編輯成多人拿找零也依原建議核對', () {
    final meal = QuickMeal(
      id: 'dinner',
      createdAt: date,
      total: 219600,
      people: const {'a': 'A', 'b': 'B', 'c': 'C', 'd': 'D'},
      payments: const {'a': 60000, 'b': 160000},
      changeReceived: const {'b': 400},
    );
    final result = verify(meal);
    expect(meal.netPaidBy('b'), 159600);
    expect(result.people['b']!.received, [54900, 49800]);
    expect(result.people['a']!.received, [5100]);
    expect(result.steps.first.receivableBefore, 104700);
    expect(result.steps.first.receivableAfter, 49800);
    expect(result.steps[1].receivableBefore, 49800);
    expect(result.steps[1].receivableAfter, 0);
    final edited = meal.edited(
      total: meal.total,
      people: meal.people,
      payments: meal.payments,
      changeReceived: const {'a': 200, 'c': 200},
    );
    final updated = verify(edited);
    expect(edited.netPaidBy('c'), -200);
    expect(updated.steps.first.dueBefore, 55100);
    expect(updated.people['a']!.received, [4900]);
    expect(result.people['a']!.received, [5100]);
  });

  test('歷史尾差留在原本人份額，同名朋友仍有獨立的轉帳與驗算', () {
    final meal = QuickMeal.recorded(
      id: 'history',
      createdAt: date,
      total: 10000,
      people: const {quickMealSelfId: '小林', 'b': '小林', 'c': '小安'},
      payerId: quickMealSelfId,
      shares: const {quickMealSelfId: 3333, 'b': 3334, 'c': 3333},
      recordedAsPersonalExpense: true,
    );
    final result = verify(meal);
    expect(result.people[quickMealSelfId]!.received, [3334, 3333]);
    expect(result.people['b']!.sent, [3334]);
    expect(meal.recordedAsPersonalExpense, isTrue);
    expect(meal.selfShare, 3333);
  });

  test('三人剛好各付 100 元，沒有轉帳步驟也能逐人驗算', () {
    final result = verify(
      QuickMeal(
        id: 'even',
        createdAt: date,
        total: 30000,
        people: const {'a': '甲', 'b': '乙', 'c': '丙'},
        payments: const {'a': 10000, 'b': 10000, 'c': 10000},
      ),
    );
    expect(result.steps, isEmpty);
    for (final person in result.people.values) {
      expect(person.sent, isEmpty);
      expect(person.received, isEmpty);
      expect(person.burden, 10000);
    }
  });
}
