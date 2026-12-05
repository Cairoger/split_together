import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:split_together/app_theme.dart';
import 'package:split_together/data/memory_repository.dart';
import 'package:split_together/domain.dart';
import 'package:split_together/screens/quick_meal_result_screen.dart';
import 'package:split_together/state.dart';

Future<AppController> _show(
  WidgetTester t,
  MemorySplitRepository repo,
  Widget page,
) async {
  final controller = AppController(repo);
  await controller.initialize();
  addTearDown(controller.dispose);
  await t.pumpWidget(
    AppScope(
      controller: controller,
      child: MaterialApp(theme: darkTheme, home: page),
    ),
  );
  await t.pumpAndSettle();
  return controller;
}

Future<void> _tap(WidgetTester t, Finder target) async {
  if (target.evaluate().isEmpty) {
    await t.scrollUntilVisible(
      target,
      160,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await Scrollable.ensureVisible(t.element(target), alignment: 0.5);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  final why = find.text('為什麼這樣轉？');
  final check = find.text('最後驗算');
  const warning = '以下為轉帳計算示意，不代表已完成實際付款。實際轉帳順序不必與示意順序相同。';

  testWidgets('從歷史展開逐筆說明，收合不更動原餐，重新載入後依更新的付款顯示', (t) async {
    final repo = MemorySplitRepository();
    await repo.setDefaultName('猴子');
    final a = await repo.createFriend('猴子');
    final b = await repo.createFriend('己銘');
    final c = await repo.createFriend('倫');
    await repo.saveQuickMeal(
      QuickMeal(
        id: 'history',
        createdAt: DateTime(2026, 12, 5),
        total: 91500,
        people: {a: '猴子', b: '己銘', c: '倫'},
        payments: {a: 45000, b: 33000, c: 13500},
      ),
    );
    final before = (await repo.load()).quickMeals.single;
    final controller = await _show(t, repo, const QuickMealHistoryScreen());
    await _tap(t, find.byKey(const ValueKey('meal-history-history')));
    expect(find.text('你未參與這餐'), findsOneWidget);
    expect(check, findsNothing);
    await _tap(t, why);
    expect(find.textContaining('猴子（你）'), findsNothing);
    for (final text in [
      '1　這餐怎麼分？',
      '2　誰多付、誰少付？',
      '3　為什麼轉給這個人？',
      warning,
      '第 1 筆　倫 → 猴子',
      r'倫還要付 NT$25，猴子還要收 NT$0。',
      '第 2 筆　倫 → 己銘',
      r'倫還要付 NT$0，己銘還要收 NT$0。',
      r'NT$450 − NT$145 ＝ NT$305',
      r'NT$330 − NT$25 ＝ NT$305',
      r'NT$135 ＋ NT$145 ＋ NT$25 ＝ NT$305',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(check, findsOneWidget);
    await _tap(t, why);
    expect(check, findsNothing);
    expect((await repo.load()).quickMeals.single, same(before));

    final edited = before.edited(
      total: before.total,
      people: before.people,
      payments: {a: 30500, b: 30500, c: 30500},
      changeReceived: const {},
    );
    await controller.change((r) => r.updateQuickMeal(before, edited));
    await t.pumpAndSettle();
    await _tap(t, why);
    expect(find.text('所有人都已付足自己的餐費，不需要轉帳。'), findsOneWidget);
    expect(find.text('3　為什麼轉給這個人？'), findsNothing);
    expect(find.text('第 1 筆　倫 → 猴子'), findsNothing);
    expect(find.text(warning), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('深色窄畫面與大字可讀到最後驗算，同名者只在本人旁標記你', (t) async {
    t.view.physicalSize = const Size(320, 540);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);

    const name = '兩位同名的聚餐朋友用很長的暱稱確認可以換行';
    final dinner = QuickMeal(
      id: 'same-name',
      createdAt: DateTime(2026),
      total: 9999999999,
      people: const {quickMealSelfId: name, 'friend': name},
      payerId: quickMealSelfId,
    );
    await _show(
      t,
      MemorySplitRepository(),
      QuickMealResultScreen(meal: dinner),
    );
    await _tap(t, why);
    expect(find.text('第 1 筆　$name → $name（你）'), findsOneWidget);
    await t.ensureVisible(check);
    await t.pumpAndSettle();
    expect(check.hitTestable(), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('先扣找零再算應收，說明順序和整桌清單相同', (t) async {
    final meal = QuickMeal(
      id: 'change',
      createdAt: DateTime(2026),
      total: 219600,
      people: const {'a': 'A', 'b': 'B', 'c': 'C', 'd': 'D'},
      payments: const {'a': 60000, 'b': 160000},
      changeReceived: const {'b': 400},
    );
    await _show(t, MemorySplitRepository(), QuickMealResultScreen(meal: meal));
    await _tap(t, why);
    expect(
      find.text(
        r'實際墊付　NT$1,600 − NT$4 ＝ NT$1,596'
        '\n'
        r'多付要收回　NT$1,596 − NT$549 ＝ NT$1,047',
      ),
      findsOneWidget,
    );
    for (final (index, transfer) in meal.transfers.indexed) {
      final from = meal.people[transfer.fromId];
      final to = meal.people[transfer.toId];
      expect(find.text('第 ${index + 1} 筆　$from → $to'), findsOneWidget);
      expect(find.text('建議轉 ${Money.format(transfer.amount)}'), findsOneWidget);
    }
    expect(find.textContaining('應收、應付都會歸零'), findsOneWidget);
  });

  testWidgets('舊餐按保存份額列出多分一分的人，不依現在的順序重分', (t) async {
    final meal = QuickMeal.recorded(
      id: 'old',
      createdAt: DateTime(2026),
      total: 10000,
      people: const {'a': '甲', 'b': '乙', 'c': '丙'},
      payerId: 'a',
      shares: const {'a': 3333, 'b': 3333, 'c': 3334},
    );
    await _show(t, MemorySplitRepository(), QuickMealResultScreen(meal: meal));
    await _tap(t, why);
    expect(find.textContaining('部分人會多分攤'), findsOneWidget);
    expect(find.text(r'丙　NT$33.34'), findsOneWidget);
    expect(find.text(r'甲、乙　各 NT$33.33'), findsOneWidget);
    expect(
      find.text(r'NT$100 − NT$33.34 − NT$33.33 ＝ NT$33.33'),
      findsOneWidget,
    );
  });
}
