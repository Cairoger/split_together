import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:split_together/app.dart';
import 'package:split_together/data/memory_repository.dart';
import 'package:split_together/domain.dart';
import 'package:split_together/screens/quick_meal_result_screen.dart';

QuickMeal dinner(
  String id,
  DateTime localDate,
  int total, {
  bool selfPaid = false,
}) {
  final guest = quickMealGuestId(id, 1);
  return QuickMeal(
    id: id,
    createdAt: localDate,
    total: total,
    payerId: selfPaid ? quickMealSelfId : guest,
    people: {quickMealSelfId: '我', guest: '小林'},
  );
}

void main() {
  testWidgets('補登上月餐費在用餐月份顯示名稱和本人份額，改日期沿用同一筆記帳', (t) async {
    final repo = MemorySplitRepository();
    final today = DateTime.now();
    final previous = DateTime(today.year, today.month, 0);
    const id = 'late';
    final meal = QuickMeal(
      id: id,
      createdAt: today,
      total: 219600,
      payerId: quickMealSelfId,
      people: {
        quickMealSelfId: '我',
        for (var n = 1; n <= 3; n++) quickMealGuestId(id, n): '朋友$n',
      },
    );
    await repo.saveQuickMeal(meal);
    await repo.setQuickMealPersonalExpense(id, true);
    final original = (await repo.load()).quickMeals.single;
    await repo.updateQuickMeal(
      original,
      original.edited(
        mealDate: previous,
        title: '月底火鍋',
        total: original.total,
        people: original.people,
        payments: original.payments,
        changeReceived: original.changeReceived,
      ),
    );
    final updated = (await repo.load()).quickMeals.single;
    expect(updated.hasSameSettlement(original), isTrue);
    expect(updated.shareText, contains(shortDate(previous)));
    expect(updated.shareText, isNot(contains('月底火鍋')));
    await t.pumpWidget(SplitTogetherApp(repository: repo));
    await t.pumpAndSettle();
    await t.tap(find.text('我的支出'));
    await t.pumpAndSettle();
    expect(find.text(r'NT$0'), findsOneWidget);
    await t.tap(find.byTooltip('上個月'));
    await t.pumpAndSettle();
    expect(find.text('月底火鍋'), findsOneWidget);
    expect(find.text('${shortDate(previous)} · 餐飲'), findsOneWidget);
    expect(find.text(r'NT$549'), findsNWidgets(2));
  });

  test('以聚餐當地日期歸入月份，跨年、月底最後一分與下月第一筆皆落在正確月份', () async {
    final repo = MemorySplitRepository();
    final dec = dinner(
      'dec',
      DateTime(2026, 12, 31, 23, 59, 59, 999, 999),
      200,
    );
    final janFirst = dinner('jan-first', DateTime(2027), 60000, selfPaid: true);
    final janLast = dinner(
      'jan-last',
      DateTime(2027, 1, 31, 23, 59, 59, 999, 999),
      1200,
    );
    final feb = dinner('feb', DateTime(2027, 2), 40000);
    final omitted = dinner('omitted', DateTime(2027, 1, 14), 50000);
    for (final meal in [feb, dec, janLast, janFirst, omitted]) {
      await repo.saveQuickMeal(meal);
    }
    for (final meal in [janLast, feb, janFirst, dec]) {
      await repo.setQuickMealPersonalExpense(meal.id, true);
    }
    final data = await repo.load();
    final january = data.personalExpenses(DateTime(2027, 1, 15).toUtc());
    expect(january.monthTotal, 30600);
    expect(january.meals.map((m) => m.id), [
      'feb',
      'jan-last',
      'jan-first',
      'dec',
    ]);
    expect(data.personalExpenses(DateTime(2026, 12, 1)).monthTotal, 100);
    expect(data.personalExpenses(DateTime(2027, 2, 1)).monthTotal, 20000);
  });

  testWidgets('支出入口顯示本月總額、依聚餐日期列出明細；點明細可回原餐從我的支出移除', (tester) async {
    final now = DateTime.now();
    final repo = MemorySplitRepository();
    final current = dinner('current', DateTime(now.year, now.month, 1), 60000);
    final previous = dinner(
      'previous',
      DateTime(now.year, now.month, 0),
      25000,
    );
    for (final meal in [current, previous]) {
      await repo.saveQuickMeal(meal);
      await repo.setQuickMealPersonalExpense(meal.id, true);
    }
    await tester.pumpWidget(SplitTogetherApp(repository: repo));
    await tester.pumpAndSettle();
    await tester.tap(find.text('我的支出'));
    await tester.pumpAndSettle();
    final header = find.widgetWithText(Card, '${now.month} 月我的餐費');
    expect(
      find.descendant(of: header, matching: find.text(r'NT$300')),
      findsOneWidget,
    );
    expect(find.text('當月支出明細'), findsOneWidget);
    final currentTile = find.byKey(const ValueKey('personal-expense-current'));
    final previousTile = find.byKey(
      const ValueKey('personal-expense-previous'),
    );
    expect(previousTile, findsNothing);
    for (final (tile, meal, amount) in [
      (currentTile, current, r'NT$300'),
      (previousTile, previous, r'NT$125'),
    ]) {
      if (tile == previousTile) {
        await tester.tap(find.byTooltip('上個月'));
        await tester.pumpAndSettle();
        expect(currentTile, findsNothing);
        expect(find.text(r'NT$125'), findsNWidgets(2));
        await tester.tap(find.text('設定'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('我的支出'));
        await tester.pumpAndSettle();
        expect(
          find.text('${previous.createdAt.toLocal().month} 月我的餐費'),
          findsOneWidget,
        );
      }
      expect(
        find.descendant(of: tile, matching: find.text('快速聚餐')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: tile,
          matching: find.text('${shortDate(meal.createdAt)} · 餐飲'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: tile, matching: find.text(amount)),
        findsOneWidget,
      );
    }

    await tester.tap(find.byTooltip('下個月'));
    await tester.pumpAndSettle();
    await tester.tap(currentTile);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<QuickMealResultScreen>(find.byType(QuickMealResultScreen))
          .meal
          .id,
      current.id,
    );
    expect(find.text(r'你要轉給小林 NT$300'), findsOneWidget);
    await tester.ensureVisible(find.text('從我的支出移除'));
    await tester.tap(find.text('從我的支出移除'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(currentTile, findsNothing);
    expect(previousTile, findsNothing);
    expect(
      find.descendant(of: header, matching: find.text(r'NT$0')),
      findsOneWidget,
    );
    expect((await repo.load()).quickMeals, hasLength(2));
  });

  testWidgets('已有聚餐可由空支出回原餐記帳，換到空月份可切回有餐費的月份', (tester) async {
    final repo = MemorySplitRepository();
    final now = DateTime.now();
    const id = 'four';
    await repo.saveQuickMeal(
      QuickMeal(
        id: id,
        createdAt: now,
        total: 219600,
        payerId: quickMealSelfId,
        people: {
          quickMealSelfId: '我',
          for (var n = 1; n <= 3; n++) quickMealGuestId(id, n): '朋友$n',
        },
      ),
    );
    await tester.pumpWidget(SplitTogetherApp(repository: repo));
    await tester.pumpAndSettle();
    Future<void> tap(Finder target) async {
      if (target.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          target,
          150,
          scrollable: find
              .descendant(
                of: find.byType(ListView).first,
                matching: find.byType(Scrollable),
              )
              .first,
        );
      }
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap(find.text('我的支出'));
    expect(find.text(r'NT$0'), findsOneWidget);
    expect(find.text('開始聚餐分帳'), findsNothing);
    await tap(find.text('查看聚餐紀錄'));
    await tap(find.byKey(const ValueKey('meal-history-four')));
    expect((await repo.load()).personalExpenses(now).monthTotal, 0);
    await tap(find.text('記入我的支出'));
    for (var n = 0; n < 2; n++) {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    expect(find.text(r'NT$549'), findsNWidgets(2));
    await tap(find.byTooltip('上個月'));
    expect(find.text('開始聚餐分帳'), findsNothing);
    await tap(find.text('切換到 ${now.year} 年 ${now.month} 月'));
    expect(find.text(r'NT$549'), findsNWidgets(2));
    expect((await repo.load()).quickMeals, hasLength(1));
  });

  test('十一月與十二月的清單與總額使用同一個月份，忽略未記帳與找零', () async {
    final repo = MemorySplitRepository();
    final nov = dinner('nov', DateTime(2026, 11, 30), 60000);
    const id = 'dec';
    final a = quickMealGuestId(id, 1),
        b = quickMealGuestId(id, 2),
        c = quickMealGuestId(id, 3);
    final dec = QuickMeal(
      id: id,
      createdAt: DateTime(2026, 12, 1),
      total: 219600,
      people: {quickMealSelfId: '我', a: '甲', b: '乙', c: '丙'},
      payments: {quickMealSelfId: 60000, a: 160000},
      changeReceived: {b: 400},
    );
    for (final meal in [
      nov,
      dec,
      dinner('ignored', DateTime(2026, 12, 2), 80000),
    ]) {
      await repo.saveQuickMeal(meal);
    }
    await repo.setQuickMealPersonalExpense(id, true);
    await repo.setQuickMealPersonalExpense(nov.id, true);
    final data = await repo.load();
    for (final (month, expected, amount) in [
      (11, nov.id, 30000),
      (12, dec.id, 54900),
    ]) {
      final result = data.personalExpenses(
        DateTime(2026, month),
        monthOnly: true,
      );
      expect(result.monthTotal, amount);
      expect(result.meals.single.id, expected);
      expect(result.meals.single.selfShare, amount);
    }
  });

  testWidgets('切換分頁保留月份與捲動位置，月內依聚餐日期排序', (tester) async {
    final repo = MemorySplitRepository();
    final now = DateTime.now();
    for (var day = 1; day <= 16; day++) {
      final meal = dinner(
        'day-$day',
        DateTime(now.year, now.month - 1, day),
        day * 200,
      );
      await repo.saveQuickMeal(meal);
      await repo.setQuickMealPersonalExpense(meal.id, true);
    }
    await tester.pumpWidget(SplitTogetherApp(repository: repo));
    await tester.pumpAndSettle();
    Future<void> tap(Finder f) async {
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tap(find.text('我的支出'));
    await tap(find.byTooltip('上個月'));
    Finder tile(int day) => find.byKey(ValueKey('personal-expense-day-$day'));
    expect(
      tester.getTopLeft(tile(16)).dy,
      lessThan(tester.getTopLeft(tile(15)).dy),
    );
    final list = find.byType(ListView);
    await tester.drag(list, const Offset(0, -580));
    await tester.pumpAndSettle();
    final scroll = find
        .descendant(of: list, matching: find.byType(Scrollable))
        .first;
    double offset() => tester.state<ScrollableState>(scroll).position.pixels;
    final before = offset();
    expect(before, greaterThan(0));
    await tap(find.text('設定'));
    await tap(find.text('我的支出'));
    expect(offset(), closeTo(before, 1));
    expect(find.text('快速聚餐'), findsWidgets);
  });

  testWidgets('深色模式、320 dp 與放大字體可開啟空白支出並閱讀引導', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 540);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final repo = MemorySplitRepository();
    await repo.setAppearance(AppAppearance.dark);
    await tester.pumpWidget(SplitTogetherApp(repository: repo));
    await tester.pumpAndSettle();
    await tester.tap(find.text('我的支出'));
    await tester.pumpAndSettle();
    expect(find.text(r'NT$0'), findsOneWidget);
    await tester.tap(find.byTooltip('上個月'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('回到本月'));
    await tester.pumpAndSettle();
    expect(find.text('${DateTime.now().month} 月我的餐費'), findsOneWidget);
    final hint = find.textContaining('在結果頁點「記入我的支出」');
    await tester.ensureVisible(hint);
    await tester.pumpAndSettle();
    expect(hint, findsOneWidget);
    final start = find.text('開始聚餐分帳');
    await tester.ensureVisible(start);
    await tester.pumpAndSettle();
    await tester.tap(start);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('meal-amount')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
