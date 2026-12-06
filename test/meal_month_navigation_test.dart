import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:split_together/app.dart';
import 'package:split_together/app_theme.dart';
import 'package:split_together/data/memory_repository.dart';
import 'package:split_together/domain.dart';
import 'package:split_together/screens/quick_meal_result_screen.dart';
import 'package:split_together/state.dart';

Finder row(String id) => find.byKey(ValueKey('meal-history-$id'));

QuickMeal meal(
  String id,
  DateTime date, {
  DateTime? dining,
  bool present = true,
  int total = 60000,
}) {
  final guest = quickMealGuestId(id, 1);
  final first = present ? quickMealSelfId : quickMealGuestId(id, 2);
  return QuickMeal(
    id: id,
    createdAt: date,
    mealDate: dining,
    title: id,
    total: total,
    people: {first: '同名', guest: '小林'},
    payerId: guest,
  );
}

Future<void> showHistory(
  WidgetTester t,
  MemorySplitRepository repo,
  DateTime today,
) async {
  final controller = AppController(repo);
  await controller.initialize();
  addTearDown(controller.dispose);
  await t.pumpWidget(
    AppScope(
      controller: controller,
      child: MaterialApp(
        theme: darkTheme,
        home: QuickMealHistoryScreen(today: today),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> show(WidgetTester t, Finder target) async {
  if (target.evaluate().isEmpty) {
    final scroll = find.byType(Scrollable).first;
    t.state<ScrollableState>(scroll).position.jumpTo(0);
    await t.pumpAndSettle();
    await t.scrollUntilVisible(target, 140, scrollable: scroll);
  }
  await Scrollable.ensureVisible(t.element(target), alignment: 0.5);
  await t.pumpAndSettle();
}

Future<void> tap(WidgetTester t, Finder target) async {
  await show(t, target);
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  for (final today in [DateTime(2027, 1, 1), DateTime(2024, 3, 1)]) {
    testWidgets('上個月以本地用餐日篩選，跨年或閏日最後一餐仍在 $today', (t) async {
      final repo = MemorySplitRepository();
      final first = DateTime(today.year, today.month - 1);
      final last = DateTime(today.year, today.month, 0);
      for (final item in [
        meal('舊資料', last.add(const Duration(hours: 23)).toUtc()),
        meal('補登', today, dining: last),
        meal('月初', first),
        meal('太早', first.subtract(const Duration(hours: 1))),
        meal('本月', today),
      ]) {
        await repo.saveQuickMeal(item);
      }
      await showHistory(t, repo, today);
      await tap(t, find.text('上個月'));
      expect(find.text(shortDate(last)), findsOneWidget);
      expect(row('補登'), findsOneWidget);
      expect(row('舊資料'), findsOneWidget);
      expect(t.getTopLeft(row('補登')).dy, lessThan(t.getTopLeft(row('舊資料')).dy));
      await show(t, row('月初'));
      expect(row('太早'), findsNothing);
      expect(row('本月'), findsNothing);
    });
  }

  testWidgets('改搜全部日期保留搜尋與出席，沒有相符項目時不提供', (t) async {
    final repo = MemorySplitRepository();
    await repo.saveQuickMeal(meal('舊餐', DateTime(2026, 12)));
    await repo.saveQuickMeal(meal('未出席', DateTime(2027), present: false));
    await showHistory(t, repo, DateTime(2027));
    await tap(t, find.text('本月'));
    await tap(t, find.text('我有參與'));
    final field = find.byType(TextField);
    await t.enterText(field, '600');
    await t.pumpAndSettle();
    final widen = find.text('改搜全部日期');
    await tap(t, widen);
    expect(row('舊餐'), findsOneWidget);
    expect(row('未出席'), findsNothing);
    expect(t.widget<TextField>(field).controller!.text, '600');
    expect(
      t.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '全部日期')).selected,
      isTrue,
    );
    expect(
      t.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '我有參與')).selected,
      isTrue,
    );
    await tap(t, find.text('本月'));
    await t.enterText(field, '完全不存在');
    await t.pumpAndSettle();
    expect(find.text('找不到符合的聚餐'), findsOneWidget);
    expect(widen, findsNothing);
  });

  testWidgets('同日同額共用標題、顯示本人份額，刪除最後一餐才移除標題，首頁保留日期', (t) async {
    final repo = MemorySplitRepository();
    final day = DateTime(2025, 5, 2);
    const id = '四人';
    final b = quickMealGuestId(id, 1);
    await repo.saveQuickMeal(
      QuickMeal(
        id: id,
        createdAt: day,
        total: 219600,
        people: {
          quickMealSelfId: '我',
          b: '乙',
          quickMealGuestId(id, 2): '丙',
          quickMealGuestId(id, 3): '丁',
        },
        payments: {quickMealSelfId: 60000, b: 160000},
        changeReceived: {b: 400},
      ),
    );
    await repo.saveQuickMeal(meal('未出席', day, total: 219600, present: false));
    await t.pumpWidget(SplitTogetherApp(repository: repo));
    await t.pumpAndSettle();
    await show(t, row(id));
    expect(
      find.descendant(
        of: row(id),
        matching: find.textContaining(shortDate(day)),
      ),
      findsOneWidget,
    );
    await tap(t, find.text('全部聚餐紀錄'));
    expect(find.text(shortDate(day)), findsOneWidget);
    expect(
      find.descendant(of: row(id), matching: find.text(r'你的餐費 NT$549')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row('未出席'), matching: find.text('你未出席')),
      findsOneWidget,
    );
    for (final target in [row(id), row('未出席')]) {
      expect(find.text(shortDate(day)), findsOneWidget);
      await show(t, target);
      await t.drag(target, const Offset(220, 0));
      await t.pumpAndSettle();
      await tap(t, find.text('刪除').hitTestable());
      await tap(t, find.text('確認刪除'));
      expect(target, findsNothing);
    }
    expect(find.text(shortDate(day)), findsNothing);
    expect(find.text('尚無聚餐紀錄'), findsOneWidget);
  });

  testWidgets('點年月跳到去年，未記入只列當月本人正份額，逐餐加入後返回更新數量與總額', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 540);
    t.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final repo = MemorySplitRepository();
    await repo.setAppearance(AppAppearance.dark);
    final now = DateTime.now();
    final month = DateTime(now.year - 1, 12);
    const zero = '零份額';
    final friend = await repo.createFriend('甲');
    await repo.saveQuickMeal(
      QuickMeal.recorded(
        id: zero,
        createdAt: month,
        total: 1,
        people: {quickMealSelfId: '我', friend: '甲'},
        payerId: friend,
        shares: {quickMealSelfId: 0, friend: 1},
      ),
    );
    for (final item in [
      meal('補登', now, dining: month),
      meal('另一餐', month, total: 20000),
      meal('已記入', month, total: 40000),
      meal('缺席', month, present: false),
      meal('其他月份', now),
    ]) {
      await repo.saveQuickMeal(item);
    }
    await repo.setQuickMealPersonalExpense('已記入', true);
    await t.pumpWidget(SplitTogetherApp(repository: repo));
    await t.pumpAndSettle();
    await tap(t, find.text('我的支出'));
    await tap(t, find.byTooltip('選擇年月'));
    await tap(t, find.byType(DropdownButton<int>));
    await t.tap(find.text('${month.year} 年').last);
    await t.pumpAndSettle();
    await tap(t, find.text('12 月'));
    await tap(t, find.text('這個月有 2 餐尚未記入｜查看'));
    await show(t, row('另一餐'));
    for (final id in [zero, '缺席', '已記入', '其他月份']) {
      expect(row(id), findsNothing);
    }
    await tap(t, row('補登'));
    await tap(t, find.text('記入我的支出'));
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(row('補登'), findsNothing);
    expect(row('另一餐'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await show(t, find.text('這個月有 1 餐尚未記入｜查看'));
    expect(find.text(r'NT$500'), findsOneWidget);
    await show(t, find.text('${month.year} 年 12 月'));
    await tap(t, find.text('回到本月'));
    await tap(t, find.text('這個月有 1 餐尚未記入｜查看'));
    expect(row('其他月份'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
