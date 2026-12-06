import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:split_together/app.dart';
import 'package:split_together/data/memory_repository.dart';
import 'package:split_together/domain.dart';

class _TestLedger extends MemorySplitRepository {
  final attempts = <String>[];
  bool failOnce = false;
  Completer<void>? pending;

  @override
  Future<void> deleteQuickMeal(QuickMeal expected) async {
    attempts.add(expected.id);
    if (failOnce) {
      failOnce = false;
      throw StateError('測試寫入失敗');
    }
    await pending?.future;
    await super.deleteQuickMeal(expected);
  }
}

Finder _row(String id) => find.byKey(ValueKey('meal-history-$id'));
Finder _expense(String id) => find.byKey(ValueKey('personal-expense-$id'));
Finder _dialogText(String part) => find.descendant(
  of: find.byType(AlertDialog),
  matching: find.textContaining(part),
);

Future<_TestLedger> _start(
  WidgetTester t, {
  bool small = false,
  bool recorded = true,
}) async {
  final repo = _TestLedger();
  final friend = await repo.createFriend('小林');
  final now = DateTime.now();
  for (final id in ['keep', 'remove']) {
    await repo.saveQuickMeal(
      QuickMeal(
        id: id,
        title: id == 'keep' ? '午餐' : '晚餐',
        createdAt: now,
        mealDate: now,
        total: 60000,
        payerId: friend,
        people: {quickMealSelfId: '我', friend: '小林'},
      ),
    );
    if (recorded) await repo.setQuickMealPersonalExpense(id, true);
  }
  if (small) {
    await repo.setAppearance(AppAppearance.dark);
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 540);
    t.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  }
  await t.pumpWidget(SplitTogetherApp(repository: repo));
  await t.pumpAndSettle();
  return repo;
}

Future<void> _reveal(WidgetTester t, Finder target) async {
  if (target.evaluate().isEmpty) {
    final scroll = find
        .descendant(
          of: find.byType(ListView).first,
          matching: find.byType(Scrollable),
        )
        .first;
    t.state<ScrollableState>(scroll).position.jumpTo(0);
    await t.pumpAndSettle();
    await t.scrollUntilVisible(target, 120, scrollable: scroll);
  }
  await t.ensureVisible(target);
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, Finder target) async {
  await _reveal(t, target);
  await t.tap(target);
  await t.pumpAndSettle();
}

Future<void> _swipe(WidgetTester t, {bool close = false}) async {
  final row = _row('remove');
  if (!close) await _reveal(t, row);
  final rect = t.getRect(row);
  final width = t.view.physicalSize.width / t.view.devicePixelRatio;
  await t.dragFrom(
    Offset(width * (close ? .8 : .25), rect.center.dy),
    Offset(close ? -width : width, 0),
  );
  await t.pumpAndSettle();
}

void main() {
  const localOnly = '這只會刪除手機上的紀錄，已分享的分帳清單不會撤回。';
  testWidgets('完整紀錄從螢幕邊緣水平滑動返回首頁，不會觸發刪除', (t) async {
    final repo = await _start(t);
    await _tap(t, find.text('全部聚餐紀錄'));
    await _reveal(t, _row('remove'));
    final y = t.getCenter(_row('remove')).dy;
    await t.dragFrom(Offset(2, y), const Offset(720, 0));
    await t.pumpAndSettle();
    expect(find.text('全部聚餐紀錄'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(repo.attempts, isEmpty);
    expect((await repo.load()).quickMeals, hasLength(2));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  testWidgets('只有完整紀錄可右滑，滑到底、滑回、取消與返回都不刪除', (t) async {
    final repo = await _start(t);
    final remove = (await repo.load()).quickMeals.singleWhere(
      (m) => m.id == 'remove',
    );
    final button = find.text('刪除').hitTestable();
    await _swipe(t);
    expect(button, findsNothing);
    await _tap(t, find.text('全部聚餐紀錄'));
    await _swipe(t);
    expect(button, findsOneWidget);
    expect(t.getCenter(button).dx, lessThan(t.getRect(_row('remove')).left));
    expect(find.byType(AlertDialog), findsNothing);
    await _swipe(t, close: true);
    expect(button, findsNothing);
    await _swipe(t);
    await _tap(t, button);
    expect(find.text('刪除這餐？'), findsOneWidget);
    expect(_dialogText(localOnly), findsOneWidget);
    for (final part in [shortDate(remove.mealDate), '晚餐', r'NT$600', '我的支出']) {
      expect(_dialogText(part), findsOneWidget);
    }
    expect(_dialogText('午餐'), findsNothing);
    await _tap(t, find.text('取消'));
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(repo.attempts, isEmpty);
    final data = await repo.load();
    expect(data.quickMeals, hasLength(2));
    expect(data.personalExpenses(DateTime.now()).monthTotal, 60000);
    expect(t.takeException(), isNull);
  });

  testWidgets('窄螢幕大字右滑刪除只影響確認的 ID，同日同額另一餐、首頁與支出同步', (t) async {
    final repo = await _start(t, small: true);
    await _tap(t, find.text('全部聚餐紀錄'));
    await _swipe(t);
    await _tap(t, find.text('刪除').hitTestable());
    expect(_dialogText('我的支出'), findsOneWidget);
    await _tap(t, find.text('確認刪除'));
    expect(repo.attempts, ['remove']);
    expect(_row('remove'), findsNothing);
    await _reveal(t, _row('keep'));
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await _reveal(t, _row('keep'));
    expect(_row('remove'), findsNothing);
    await _tap(t, find.text('我的支出'));
    await _reveal(t, _expense('keep'));
    expect(_expense('remove'), findsNothing);
    expect(find.text(r'NT$300'), findsNWidgets(2));
    final data = await repo.load();
    expect(data.quickMeals.single.id, 'keep');
    expect(data.activeFriends.single.name, '小林');
    expect(t.takeException(), isNull);
  });

  testWidgets('從支出開明細刪除，失敗保留原餐費，重試只寫一次並返回支出', (t) async {
    final repo = await _start(t, small: true);
    await _tap(t, find.text('我的支出'));
    await _tap(t, _expense('remove'));
    await _tap(t, find.byTooltip('更多操作'));
    await _tap(t, find.text('刪除這餐'));
    expect(_dialogText('晚餐'), findsOneWidget);
    expect(_dialogText('我的支出'), findsOneWidget);
    expect(_dialogText(localOnly), findsOneWidget);
    repo.failOnce = true;
    await _tap(t, find.text('確認刪除'));
    expect(_dialogText('刪除失敗'), findsOneWidget);
    expect(repo.attempts, ['remove']);
    expect(
      (await repo.load()).personalExpenses(DateTime.now()).monthTotal,
      60000,
    );
    final gate = Completer<void>();
    repo.pending = gate;
    final retry = find.text('再試一次');
    await _reveal(t, retry);
    await t.tap(retry);
    await t.tap(retry);
    await t.pump();
    expect(repo.attempts, ['remove', 'remove']);
    expect((await repo.load()).quickMeals, hasLength(2));
    gate.complete();
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('聚餐分帳結果'), findsNothing);
    await _reveal(t, _expense('keep'));
    expect(_expense('remove'), findsNothing);
    expect(
      (await repo.load()).personalExpenses(DateTime.now()).monthTotal,
      30000,
    );
    expect(t.takeException(), isNull);
  });

  testWidgets('確認期間才記入餐費時停止刪除，重新確認才顯示連動提醒', (t) async {
    final repo = await _start(t, recorded: false);
    await _tap(t, _row('remove'));
    await _tap(t, find.byTooltip('更多操作'));
    await _tap(t, find.text('刪除這餐'));
    expect(_dialogText('我的支出'), findsNothing);
    await repo.setQuickMealPersonalExpense('remove', true);
    await _tap(t, find.text('確認刪除'));
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.textContaining('尚未刪除'), findsOneWidget);
    expect((await repo.load()).quickMeals, hasLength(2));
    await _tap(t, find.byTooltip('更多操作'));
    await _tap(t, find.text('刪除這餐'));
    expect(_dialogText('我的支出'), findsOneWidget);
    await _tap(t, find.text('取消'));
  });

  testWidgets('未記帳的明細不誤報連動餐費，系統返回取消確認', (t) async {
    final repo = await _start(t, recorded: false);
    await _tap(t, _row('remove'));
    await _tap(t, find.byTooltip('更多操作'));
    await _tap(t, find.text('刪除這餐'));
    expect(_dialogText('晚餐'), findsOneWidget);
    expect(_dialogText('我的支出'), findsNothing);
    expect(_dialogText(localOnly), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('聚餐分帳結果'), findsOneWidget);
    expect(repo.attempts, isEmpty);
    expect((await repo.load()).quickMeals, hasLength(2));
  });
}
