import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:split_together/app_theme.dart';
import 'package:split_together/data/memory_repository.dart';
import 'package:split_together/domain.dart';
import 'package:split_together/screens/meal_image_screen.dart';
import 'package:split_together/screens/quick_meal_changes.dart';
import 'package:split_together/screens/quick_meal_result_screen.dart';
import 'package:split_together/state.dart';

const me = quickMealSelfId;
final date = DateTime(2026, 12, 5);
Future<QuickMeal> _save(
  MemorySplitRepository repo,
  String id, {
  bool owe = false,
  bool even = false,
}) async {
  final people = {
    me: '我',
    for (var i = 1; i <= 3; i++)
      quickMealGuestId(id, i): ['小林', '小安', '小明'][i - 1],
  };
  final meal = QuickMeal(
    id: id,
    title: id,
    createdAt: date,
    people: people,
    total: 120000,
    payments: even
        ? {for (final person in people.keys) person: 30000}
        : {owe ? people.keys.elementAt(1) : me: 120000},
  );
  await repo.saveQuickMeal(meal);
  return meal;
}

Future<AppController> _show(
  WidgetTester t,
  MemorySplitRepository repo,
  Widget page, {
  bool narrow = false,
}) async {
  if (narrow) {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 540);
    t.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  }
  final app = AppController(repo);
  await app.initialize();
  addTearDown(app.dispose);
  await t.pumpWidget(
    AppScope(
      controller: app,
      child: MaterialApp(theme: narrow ? darkTheme : lightTheme, home: page),
    ),
  );
  await t.pumpAndSettle();
  return app;
}

Future<void> _reveal(WidgetTester t, Finder target) async {
  if (target.evaluate().isEmpty) {
    final list = find
        .descendant(
          of: find.byType(ListView).first,
          matching: find.byType(Scrollable),
        )
        .first;
    t.state<ScrollableState>(list).position.jumpTo(0);
    await t.pumpAndSettle();
    await t.scrollUntilVisible(target, 180, scrollable: list);
  }
  await t.ensureVisible(target);
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, Finder target) async {
  await _reveal(t, target);
  await t.tap(target);
  await t.pumpAndSettle();
}

class _FailMark extends MemorySplitRepository {
  bool fail = true;
  @override
  Future<void> setMealTransfer(
    QuickMeal expected,
    MealTransferMark mark,
    bool confirmed,
  ) async {
    if (fail) throw StateError('write failed');
    return super.setMealTransfer(expected, mark, confirmed);
  }
}

void main() {
  Finder buttonFor(QuickMeal meal, Transfer transfer) => find.descendant(
    of: find.byKey(ValueKey(mealMark(meal, transfer))),
    matching: find.byType(TextButton),
  );
  testWidgets('手動標記兩筆收款顯示 600／900，取消及收齊後維持原分享金額和個人餐費', (t) async {
    final repo = MemorySplitRepository();
    final meal = await _save(repo, '午餐');
    await repo.setQuickMealPersonalExpense(meal.id, true);
    await _show(t, repo, QuickMealResultScreen(meal: meal));
    for (var i = 0; i < 2; i++) {
      await _tap(t, buttonFor(meal, meal.transfers[i]));
    }
    await _reveal(t, find.text(r'已收到 NT$600／NT$900'));
    expect(find.text('已收到 · 取消標記'), findsNWidgets(2));
    await _tap(t, buttonFor(meal, meal.transfers.first));
    expect((await repo.load()).progressFor(meal).confirmedCount, 1);
    for (final i in [0, 2]) {
      await _tap(t, buttonFor(meal, meal.transfers[i]));
    }
    await _reveal(t, find.text('全桌已結清 · 共 3 筆'));
    await _reveal(t, find.text(r'這餐你已收齊 NT$900'));
    expect(find.textContaining('複製給'), findsNothing);
    final data = await repo.load();
    expect(data.quickMeals.single.shareText, meal.shareText);
    expect(data.personalExpenses(date).monthTotal, 30000);
  });

  testWidgets('歷史的尚未結清與日期、出席和搜尋共同篩選；進入結果後標記並返回會更新', (t) async {
    final repo = MemorySplitRepository();
    final paid = await _save(repo, '午餐 A');
    final due = await _save(repo, '午餐 B');
    await _save(repo, '午餐 C', even: true);
    for (final x in paid.transfers) {
      await repo.setMealTransfer(paid, mealMark(paid, x), true);
    }
    await _show(t, repo, QuickMealHistoryScreen(today: date));
    await t.enterText(find.byType(TextField), '1200');
    await _tap(t, find.text('本月'));
    await _tap(t, find.text('我有參與'));
    await _tap(t, find.text('尚未結清'));
    expect(find.text('午餐 A'), findsNothing);
    expect(find.text('午餐 C'), findsNothing);
    await _tap(t, find.text('午餐 B'));
    for (final transfer in due.transfers) {
      await _tap(t, buttonFor(due, transfer));
    }
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.text('找不到符合的聚餐'), findsOneWidget);
    await _tap(t, find.text('清除篩選'));
    await _reveal(t, find.text('午餐 A'));
    expect(find.text('午餐 B'), findsOneWidget);
  });

  testWidgets('開啟銀行、文字分享或直接預覽圖片都不算付款，未手動確認前進度不變', (t) async {
    final repo = MemorySplitRepository();
    final meal = await _save(repo, '朋友先付', owe: true);
    await repo.setBankApp(
      const BankAppChoice(id: 'tw.gov.post.mpost', label: '行動郵局'),
    );
    final calls = <String>[];
    final messenger = t.binding.defaultBinaryMessenger;
    for (final name in [
      'split_together/bank_launcher',
      'split_together/meal_share',
    ]) {
      final channel = MethodChannel(name);
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return call.method == 'openApp' ? true : null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    }
    await _show(t, repo, QuickMealResultScreen(meal: meal));
    expect(calls, isEmpty);
    await _tap(t, find.text('開啟我的行動郵局 App'));
    await _tap(t, find.text('分享分帳清單'));
    await _tap(t, find.text('開啟系統分享'));
    await _tap(t, find.text('分帳圖片'));
    expect(find.byType(MealImageScreen), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    expect(calls, ['openApp', 'shareText']);
    expect((await repo.load()).mealExtras.marks, isEmpty);
    expect(
      (await repo.load()).quickMeals.single.recordedAsPersonalExpense,
      isFalse,
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('深色小螢幕大字，寫入失敗未標記，手動已轉出隱藏銀行，取消恢復', (t) async {
    final repo = _FailMark();
    final meal = await _save(repo, '晚餐', owe: true);
    await _show(t, repo, QuickMealResultScreen(meal: meal), narrow: true);
    await _tap(t, find.text('標記已轉出'));
    expect(find.text('無法更新收付款標記，請再試一次。'), findsOneWidget);
    expect((await repo.load()).mealExtras.marks, isEmpty);
    repo.fail = false;
    await _tap(t, find.text('標記已轉出'));
    await _reveal(t, find.text(r'這餐你已付款 NT$300'));
    expect(find.text('選擇我的轉帳 App'), findsNothing);
    await _tap(t, find.text('已轉出 · 取消標記'));
    await _reveal(t, find.text('選擇我的轉帳 App'));
    expect((await repo.load()).mealExtras.marks, isEmpty);
    expect(t.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('更新前提醒、舊款需核對，不會套用到新金額，移除前還可取消', (t) async {
    final repo = MemorySplitRepository();
    final meal = await _save(repo, '宵夜');
    final changed = meal.edited(
      total: 160000,
      people: meal.people,
      payments: const {me: 160000},
      changeReceived: const {},
    );
    await repo.setMealTransfer(
      meal,
      mealMark(meal, meal.transfers.first),
      true,
    );
    final app = await _show(t, repo, QuickMealResultScreen(meal: meal));
    final ctx = t.element(find.byType(QuickMealResultScreen));
    showDialog<void>(
      context: ctx,
      builder: (_) => AlertDialog(
        scrollable: true,
        content: QuickMealChanges(original: meal, updated: changed),
      ),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('1 筆舊收付款標記'), findsOneWidget);
    Navigator.pop(ctx);
    await t.pumpAndSettle();
    await app.change((r) => r.updateQuickMeal(meal, changed));
    await t.pumpAndSettle();
    await _reveal(t, find.text('需核對的舊標記'));
    expect(find.text('標記已收到'), findsNWidgets(3));
    await _tap(t, find.text('移除舊標記'));
    await _tap(t, find.text('取消'));
    expect(app.data.progressFor(changed).review, hasLength(1));
    await _tap(t, find.text('移除舊標記'));
    await _tap(t, find.widgetWithText(FilledButton, '移除舊標記'));
    expect(app.data.progressFor(changed).review, isEmpty);
    expect(app.data.progressFor(changed).confirmedCount, 0);
  });

  testWidgets('Android 整桌文字預覽進圖片再取消，不傳送、不寫標記，個別提醒無圖片入口', (t) async {
    final repo = MemorySplitRepository();
    final meal = await _save(repo, '私人餐名');
    final calls = <MethodCall>[];
    const channel = MethodChannel('split_together/meal_share');
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await _show(t, repo, QuickMealResultScreen(meal: meal), narrow: true);
    await _tap(t, find.text('分享分帳清單'));
    await _tap(t, find.text('預覽分帳圖片'));
    expect(find.byType(MealImageScreen), findsOneWidget);
    expect(find.text('私人餐名'), findsNothing);
    await t.pageBack();
    await t.pumpAndSettle();
    await _tap(t, find.text('取消'));
    await _tap(t, find.text('複製給小林'));
    expect(find.text('預覽分帳圖片'), findsNothing);
    expect(calls, isEmpty);
    expect((await repo.load()).mealExtras.marks, isEmpty);
    expect(t.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
