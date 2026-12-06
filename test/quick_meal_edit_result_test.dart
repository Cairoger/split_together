import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:split_together/app.dart';
import 'package:split_together/data/memory_repository.dart';
import 'package:split_together/domain.dart';

const self = quickMealSelfId;
const reminder = '如果已分享舊清單，請重新分享';
Finder key(String value) => find.byKey(ValueKey(value));

Future<void> launch(WidgetTester t, MemorySplitRepository repo) async {
  await t.pumpWidget(SplitTogetherApp(repository: repo));
  await t.pumpAndSettle();
}

Future<void> reveal(WidgetTester t, Finder target) async {
  if (target.evaluate().isEmpty) {
    final list = find
        .descendant(
          of: find.byType(ListView).first,
          matching: find.byType(Scrollable),
        )
        .first;
    final position = t.state<ScrollableState>(list).position;
    position.jumpTo(position.minScrollExtent);
    await t.pumpAndSettle();
    await t.scrollUntilVisible(target, 200, scrollable: list);
  }
  await Scrollable.ensureVisible(t.element(target), alignment: 0.5);
  await t.pumpAndSettle();
}

Future<void> tap(WidgetTester t, Finder target) async {
  await reveal(t, target);
  await t.tap(target);
  await t.pumpAndSettle();
}

Future<void> back(WidgetTester t) async {
  await t.binding.handlePopRoute();
  await t.pumpAndSettle();
}

Future<void> submit(WidgetTester t) async {
  await tap(t, key('meal-save'));
  await tap(t, find.widgetWithText(FilledButton, '確認更新'));
}

void main() {
  testWidgets('多人付款的編輯預覽與已儲存結果用同一句話說明找零，只標示拿到找零的人', (t) async {
    final repo = MemorySplitRepository();
    const id = 'change-preview';
    final b = quickMealGuestId(id, 1),
        c = quickMealGuestId(id, 2),
        d = quickMealGuestId(id, 3);
    final dinner = QuickMeal(
      id: id,
      createdAt: DateTime(2026, 12, 1),
      total: 219600,
      people: {self: '我', b: 'B', c: 'C', d: 'D'},
      payments: {self: 60000, b: 160000},
      changeReceived: {c: 400},
    );
    await repo.saveQuickMeal(dinner);
    await launch(t, repo);
    await tap(t, key('meal-history-$id'));
    await tap(t, find.text('為什麼這樣轉？'));
    const reason = r'自己的餐費 NT$549，加上拿到的找零 NT$4，共需補 NT$553';
    Future<void> verifyRows() async {
      await reveal(t, key('meal-share-$c'));
      expect(find.text(reason), findsOneWidget);
      expect(find.text(r'已付 NT$600 · 應收 NT$51'), findsOneWidget);
      expect(find.text(r'已付 NT$1,600 · 應收 NT$1,051'), findsOneWidget);
      expect(find.text(r'已付 NT$0 · 應付 NT$549'), findsOneWidget);
      expect(find.textContaining(r'找零 NT$0'), findsNothing);
    }

    await verifyRows();
    expect(find.textContaining(r'-NT$4'), findsNothing);
    expect(find.textContaining(r'NT$549 ＋ NT$4 ＝ NT$553'), findsOneWidget);
    expect(find.text(r'NT$553 − NT$4（先拿到的找零） ＝ NT$549'), findsOneWidget);
    await tap(t, find.text('編輯這餐'));
    await tap(t, key('meal-preview'));
    await verifyRows();
    expect((await repo.load()).quickMeals.single.sameContents(dinner), isTrue);
    expect(t.takeException(), isNull);
  });

  testWidgets('更新總額或只改日期都可預覽最新清單，取消不複製也不分享', (t) async {
    final repo = MemorySplitRepository();
    const id = 'revised';
    await repo.saveQuickMeal(
      QuickMeal(
        id: id,
        createdAt: DateTime(2026, 3, 10),
        total: 90000,
        payerId: self,
        people: {
          self: '我',
          quickMealGuestId(id, 1): '甲',
          quickMealGuestId(id, 2): '乙',
        },
      ),
    );
    final messenger = t.binding.defaultBinaryMessenger;
    const share = MethodChannel('split_together/meal_share');
    final calls = <String>[];
    messenger.setMockMethodCallHandler(share, (call) async {
      calls.add(call.method);
      return null;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') calls.add(call.method);
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(share, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });
    await launch(t, repo);
    await tap(t, key('meal-history-$id'));
    for (final dateOnly in [false, true]) {
      await tap(t, find.text('編輯這餐'));
      if (dateOnly) {
        await tap(t, key('meal-day'));
        await t.tap(find.text('9'));
        await t.tap(find.text('確定'));
      } else {
        await reveal(t, key('meal-amount'));
        await t.enterText(key('meal-amount'), '990');
      }
      await t.pumpAndSettle();
      await submit(t);
      await tap(t, find.text('預覽新版'));
      final updated = (await repo.load()).quickMeals.single;
      expect(updated.shareText, contains(r'每人 NT$330'));
      expect(updated.mealDate, DateTime(2026, 3, dateOnly ? 9 : 10));
      expect(find.text(updated.shareText), findsOneWidget);
      await tap(t, find.text('取消'));
      expect(calls, isEmpty);
    }
  });

  testWidgets('從歷史改四元找零，回原結果應收從五十一變四十七，支出仍五百四十九', (t) async {
    final repo = MemorySplitRepository();
    const id = 'dinner';
    final b = quickMealGuestId(id, 1);
    final original = QuickMeal(
      id: id,
      createdAt: DateTime.utc(2026, 11, 9),
      total: 219600,
      people: {
        self: '我',
        b: '小柏',
        quickMealGuestId(id, 2): '小辰',
        quickMealGuestId(id, 3): '小冬',
      },
      payments: {self: 60000, b: 160000},
      changeReceived: {b: 400},
    );
    await repo.saveQuickMeal(original);
    await repo.setQuickMealPersonalExpense(id, true);

    const share = MethodChannel('split_together/meal_share');
    final messenger = t.binding.defaultBinaryMessenger;
    final shared = <String>[], copied = <String>[];
    messenger.setMockMethodCallHandler(share, (call) async {
      shared.add(call.arguments as String);
      return null;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(share, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });

    await launch(t, repo);
    await tap(t, find.text('全部聚餐紀錄'));
    final tile = key('meal-history-$id');
    await tap(t, tile);
    expect(find.text(r'這餐你應收 NT$51'), findsOneWidget);
    await tap(t, find.text('編輯這餐'));
    await tap(t, key('meal-change-$b'));
    await tap(t, key('meal-change-$self'));
    await tap(t, key('meal-save'));
    expect(find.text(r'你應收 NT$51 → NT$47'), findsOneWidget);
    expect(find.text(r'你的餐費仍是 NT$549'), findsOneWidget);
    expect(find.text(r'小柏拿找零 NT$4 → NT$0'), findsOneWidget);
    await tap(t, find.text('返回修改'));
    expect((await repo.load()).quickMeals.single.changeReceived, {b: 400});
    await submit(t);

    expect(find.text(reminder), findsOneWidget);
    expect(find.text(r'這餐你應收 NT$47'), findsOneWidget);
    expect(find.text(r'這餐你應收 NT$51'), findsNothing);
    expect(shared, isEmpty);
    expect(copied, isEmpty);
    final data = await repo.load();
    final latest = data.quickMeals.single;
    expect(latest.id, id);
    expect(latest.createdAt, original.createdAt);
    expect(latest.recordedAsPersonalExpense, isTrue);
    expect(data.personalExpenses(original.createdAt).monthTotal, 54900);
    await tap(t, find.text('分享分帳清單'));
    await tap(t, find.text('開啟系統分享'));
    await tap(t, find.text('複製簡版清單'));
    expect(shared.single, latest.shareText);
    expect(copied.single, latest.shareText);
    expect(shared.single, contains(r'找零：我 NT$4'));
    expect(shared.single, isNot(original.shareText));
    await back(t);
    expect(tile, findsOneWidget);
    await tap(t, tile);
    expect(find.text(r'這餐你應收 NT$47'), findsOneWidget);
  });

  testWidgets('從我的支出修改帳單，返回清單只保留原日期的一筆新版份額', (t) async {
    final repo = MemorySplitRepository();
    const id = 'monthly';
    final now = DateTime.now();
    final date = DateTime(now.year, now.month - 1, 1, 12);
    final friend = quickMealGuestId(id, 1);
    await repo.saveQuickMeal(
      QuickMeal(
        id: id,
        createdAt: date,
        total: 120000,
        payerId: friend,
        people: {
          self: '我',
          friend: '小柏',
          quickMealGuestId(id, 2): '小辰',
          quickMealGuestId(id, 3): '小冬',
        },
      ),
    );
    await repo.setQuickMealPersonalExpense(id, true);
    await launch(t, repo);
    await tap(t, find.text('我的支出'));
    await tap(t, find.byTooltip('上個月'));
    final tile = key('personal-expense-$id');
    expect(
      find.descendant(of: tile, matching: find.text(r'NT$300')),
      findsOneWidget,
    );
    await tap(t, tile);
    await tap(t, find.text('編輯這餐'));
    final amount = key('meal-amount');
    await reveal(t, amount);
    await t.enterText(amount, '1600');
    await t.pumpAndSettle();
    await submit(t);
    expect(find.text(r'你要轉給小柏 NT$400'), findsOneWidget);
    await back(t);
    expect(tile, findsOneWidget);
    expect(
      find.descendant(of: tile, matching: find.text(r'NT$400')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: tile, matching: find.text('${shortDate(date)} · 餐飲')),
      findsOneWidget,
    );
    final updated = (await repo.load()).personalExpenses(date);
    expect(updated.monthTotal, 40000);
    expect(updated.meals.single.id, id);
  });

  testWidgets('更換墊付朋友後收款入口改用新朋友資料，清除先前的複製狀態', (t) async {
    final repo = MemorySplitRepository();
    final oldPayer = await repo.createFriend('原付款人');
    final newPayer = await repo.createFriend('新付款人');
    const oldAccount = '001234560001', newAccount = '001234560002';
    await repo.setFriendAccount(oldPayer, '822', oldAccount);
    await repo.setFriendAccount(newPayer, '812', newAccount);
    await repo.saveQuickMeal(
      QuickMeal(
        id: 'bank',
        createdAt: DateTime.utc(2026),
        total: 90000,
        people: {self: '我', oldPayer: '原付款人', newPayer: '新付款人'},
        payerId: oldPayer,
      ),
    );
    const channel = MethodChannel('split_together/bank_launcher');
    final messenger = t.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await launch(t, repo);
    await tap(t, key('meal-history-bank'));
    await tap(t, key('meal-bank-copy-account'));
    expect(find.text('已複製原付款人的收款帳號。'), findsOneWidget);
    await tap(t, find.text('編輯這餐'));
    await tap(t, key('meal-payer-$oldPayer'));
    await tap(t, key('meal-payer-$newPayer'));
    await submit(t);
    expect(find.text(r'你要轉給新付款人 NT$300'), findsOneWidget);
    expect(find.textContaining('末四碼 0002'), findsOneWidget);
    expect(find.textContaining('末四碼 0001'), findsNothing);
    expect(find.text('已複製原付款人的收款帳號。'), findsNothing);
    await tap(t, key('meal-bank-copy-account'));
    expect(calls.map((c) => (c.method, c.arguments)), [
      ('copyAccount', oldAccount),
      ('copyAccount', newAccount),
    ]);
    expect(
      (await repo.load()).quickMeals.single.recordedAsPersonalExpense,
      isFalse,
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
