import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:split_together/domain.dart';
import 'package:split_together/screens/quick_meal_changes.dart';

QuickMeal dinner(String payer) => QuickMeal(
  id: 'meal',
  createdAt: DateTime.utc(2026),
  total: 30000,
  people: const {quickMealSelfId: '我', 'a': '小林', 'b': '小林'},
  payerId: payer,
);

class _Reordered extends QuickMeal {
  _Reordered(QuickMeal source)
    : _rows = source.transfers.reversed.toList(),
      super.recorded(
        id: source.id,
        createdAt: source.createdAt,
        total: source.total,
        people: source.people,
        shares: source.shares,
        payments: source.payments,
      );
  final List<Transfer> _rows;
  @override
  List<Transfer> get transfers => _rows;
}

void main() {
  test('建議順序不同仍是同一份結算，換成同名收款人則不同', () {
    final a = dinner('a');
    expect(a.hasSameSettlement(_Reordered(a)), isTrue);
    expect(a.hasSameSettlement(dinner('b')), isFalse);
  });
  testWidgets('同名收款人以 ID 區分，列出移除和新增，展開只顯示新版', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: QuickMealChanges(
              original: dinner('a'),
              updated: dinner('b'),
            ),
          ),
        ),
      ),
    );
    expect(find.text(r'不再建議 · 我 → 小林（1）　NT$100'), findsOneWidget);
    expect(find.text(r'新增 · 我 → 小林（2）　NT$100'), findsOneWidget);
    expect(find.textContaining('你應付'), findsNothing);
    expect(find.text(r'我 → 小林（2）　NT$100'), findsNothing);
    await tester.tap(find.text('更新後的轉帳清單'));
    await tester.pumpAndSettle();
    expect(find.text(r'我 → 小林（2）　NT$100'), findsOneWidget);
    expect(find.text(r'我 → 小林（1）　NT$100'), findsNothing);
  });
}
