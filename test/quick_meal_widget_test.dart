import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:split_together/app.dart';
import 'package:split_together/data/memory_repository.dart';
import 'package:split_together/domain.dart';

Finder _key(String value) => find.byKey(ValueKey(value));
Finder _attendee(String id) => _key('meal-attendee-$id');
Finder _payer(String id) => _key('meal-payer-$id');

Future<void> _launch(
  WidgetTester tester,
  MemorySplitRepository repo, {
  Size size = const Size(430, 900),
  double scale = 1,
  bool openForm = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(SplitTogetherApp(repository: repo));
  await tester.pumpAndSettle();
  if (openForm) await _tap(tester, find.text('開始聚餐分帳'));
}

Future<void> _show(WidgetTester tester, Finder target) async {
  if (target.evaluate().isEmpty) {
    final scrollable = find
        .descendant(
          of: find.byType(ListView).first,
          matching: find.byType(Scrollable),
        )
        .first;
    final position = tester.state<ScrollableState>(scrollable).position;
    position.jumpTo(position.minScrollExtent);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(target, 200, scrollable: scrollable);
  }
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await _show(tester, target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _amount(WidgetTester tester, String value) async {
  final field = _key('meal-amount');
  await _show(tester, field);
  await tester.enterText(field, value);
  await tester.pumpAndSettle();
}

Future<void> _cashAmount(
  WidgetTester tester,
  String kind,
  String id,
  String amount,
) async {
  final field = _key('meal-$kind-amount-$id');
  await _show(tester, field);
  await tester.enterText(field, amount);
  await tester.pumpAndSettle();
}

Future<bool> _canSave(WidgetTester tester) async {
  final button = _key('meal-save');
  await _show(tester, button);
  return tester.widget<FilledButton>(button).onPressed != null;
}

Future<void> _saveMeal(
  WidgetTester tester,
  List<String> attendees,
  String payer,
) async {
  for (final id in attendees) {
    await _tap(tester, _attendee(id));
  }
  await _tap(tester, _payer(payer));
  await _amount(tester, '900');
  expect(_key('meal-bank-open'), findsNothing);
  await _tap(tester, _key('meal-save'));
  expect(find.text('聚餐分帳結果'), findsOneWidget);
}

({List<String> sent, List<String> copied}) _captureLists(WidgetTester tester) {
  const share = MethodChannel('split_together/meal_share');
  final messenger = tester.binding.defaultBinaryMessenger;
  final sent = <String>[], copied = <String>[];
  messenger.setMockMethodCallHandler(share, (call) async {
    expect(call.method, 'shareText');
    sent.add(call.arguments as String);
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
  return (sent: sent, copied: copied);
}

void main() {
  testWidgets('移除付款人先核對全額與找零，取消保留金額，確認才改為單人', (t) async {
    final repo = MemorySplitRepository();
    final a = await repo.createFriend('甲');
    final b = await repo.createFriend('乙');
    final c = await repo.createFriend('丙');
    final d = await repo.createFriend('丁');
    await _launch(t, repo, size: const Size(320, 540), scale: 1.6);
    await _amount(t, '2196');
    for (final id in [a, b, c, d]) {
      await _tap(t, _attendee(id));
    }
    await _tap(t, _payer(a));
    await _tap(t, find.text('新增付款人'));
    await _tap(t, _payer(b));
    await _tap(t, _key('meal-confirm-payers'));
    await _cashAmount(t, 'payer', a, '600');
    await _cashAmount(t, 'payer', b, '1600');
    await _tap(t, _key('meal-change-$c'));
    await _tap(t, find.text('新增付款人'));
    await _tap(t, _payer(d));
    expect(await _canSave(t), isFalse);
    await _tap(t, find.text('取消新增'));
    expect(await _canSave(t), isTrue);
    await _tap(t, _attendee(d));
    expect(find.byType(AlertDialog), findsNothing);
    await _tap(t, _attendee(b));
    expect(find.textContaining(r'移除乙的交付 NT$1,600'), findsOneWidget);
    expect(find.textContaining(r'只剩甲先付，將改為支付全額 NT$2,196'), findsOneWidget);
    expect(find.textContaining(r'清除丙的找零 NT$4'), findsOneWidget);
    expect(find.textContaining('還差'), findsNothing);
    await _tap(t, find.text('取消'));
    expect(t.widget<FilterChip>(_attendee(b)).selected, isTrue);
    expect(t.widget<CheckboxListTile>(_key('meal-change-$c')).value, isTrue);
    expect(find.text(r'交給店家合計 NT$2,200'), findsOneWidget);
    await _tap(t, _attendee(b));
    await _tap(t, find.text('確認移除'));
    expect(find.text(r'先付全額 NT$2,196'), findsOneWidget);
    expect(find.text('誰拿了找零？'), findsNothing);
    await _tap(t, _key('meal-save'));
    final saved = (await repo.load()).quickMeals.single;
    expect(saved.payments, {a: 219600});
    expect(saved.changeReceived, isEmpty);
    expect(saved.people.keys, unorderedEquals([a, c]));
    expect(t.takeException(), isNull);
  });

  testWidgets('缺項依序定位，鍵盤開啟仍能跳到交付與找零，不填值也不開鍵盤', (t) async {
    final repo = MemorySplitRepository();
    final a = await repo.createFriend('甲');
    final b = await repo.createFriend('乙');
    await _launch(t, repo, size: const Size(320, 540), scale: 1.6);
    final hint = _key('meal-missing');
    Future<void> jump(String text, Finder target) async {
      expect(t.widget<Text>(hint).data, text);
      await _tap(t, hint);
      expect(target.hitTestable(), findsOneWidget);
      expect(t.testTextInput.isVisible, isFalse);
    }

    await jump('請輸入有效的帳單總額｜前往帳單', _key('meal-amount'));
    await _amount(t, '2196');
    await jump('請至少選兩位出席者｜前往出席', find.text('這餐有哪些人？'));
    await _tap(t, _attendee(a));
    await _tap(t, _attendee(b));
    await jump('請選擇付款人｜前往付款', find.text('誰先付？'));
    await _tap(t, _payer(a));
    await _tap(t, find.text('新增付款人'));
    await _tap(t, _payer(b));
    await _tap(t, _key('meal-confirm-payers'));
    t.view.viewInsets = const FakeViewPadding(bottom: 190);
    addTearDown(t.view.resetViewInsets);
    await t.pumpAndSettle();
    await _cashAmount(t, 'payer', a, '600');
    await jump('請填妥乙的交付金額｜前往付款', _key('meal-payer-amount-$b'));
    await _cashAmount(t, 'payer', b, '1600');
    await jump(r'還有 NT$4 找零未分配｜前往找零', find.text('誰拿了找零？'));
    expect(t.widget<CheckboxListTile>(_key('meal-change-$a')).value, isFalse);
    expect(await _canSave(t), isFalse);
    await _tap(t, _key('meal-change-$a'));
    await _tap(t, _key('meal-change-$b'));
    await _cashAmount(t, 'change', a, '2');
    await jump('請填妥乙的找零金額｜前往找零', _key('meal-change-amount-$b'));
    await _cashAmount(t, 'change', b, '2');
    expect(await _canSave(t), isTrue);
    expect(t.takeException(), isNull);
  });

  testWidgets('反序重填同餐先提醒，查看舊帳返回仍保留草稿，明確新增才有第二餐', (t) async {
    final repo = MemorySplitRepository();
    const me = quickMealSelfId;
    final lin = await repo.createFriend('小林');
    final an = await repo.createFriend('小安');
    final wu = await repo.createFriend('小吳');
    await repo.saveQuickMeal(
      QuickMeal(
        id: 'previous',
        createdAt: DateTime.utc(2020),
        mealDate: DateTime.now(),
        total: 219600,
        people: {me: '我', lin: '小林', an: '小安', wu: '小吳'},
        payments: {me: 60000, lin: 160000},
        changeReceived: {lin: 400},
      ),
    );
    await _launch(t, repo);
    await _amount(t, '2196');
    for (final id in [wu, an, lin, me]) {
      await _tap(t, _attendee(id));
    }
    await _tap(t, _payer(lin));
    await _tap(t, find.text('新增付款人'));
    await _tap(t, _payer(me));
    await _tap(t, _key('meal-confirm-payers'));
    await _cashAmount(t, 'payer', lin, '1600');
    await _cashAmount(t, 'payer', me, '600');
    await _tap(t, _key('meal-change-$lin'));
    await _tap(t, _key('meal-save'));
    expect(find.text('這餐可能已經存過了'), findsOneWidget);
    await t.tap(find.text('查看舊帳'));
    await t.pumpAndSettle();
    expect(find.text('聚餐分帳結果'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect((await repo.load()).quickMeals, hasLength(1));
    expect(await _canSave(t), isTrue);
    await _tap(t, _key('meal-save'));
    await t.tap(find.text('仍然新增'));
    await t.pumpAndSettle();
    final meals = (await repo.load()).quickMeals;
    expect(meals, hasLength(2));
    expect(meals.map((m) => m.id).toSet(), hasLength(2));
    expect(meals.first.changeReceived, {lin: 400});
  });

  testWidgets('編輯名稱與用餐日可跨月，首頁與歷史可分辨同日同額，清除名稱不影響分享', (t) async {
    final repo = MemorySplitRepository();
    final lin = await repo.createFriend('小林');
    final day = DateTime(2026, 12, 1);
    for (final id in ['lunch', 'dinner']) {
      await repo.saveQuickMeal(
        QuickMeal(
          id: id,
          createdAt: day,
          mealDate: day,
          title: id == 'lunch' ? '午餐' : '晚餐',
          total: 60000,
          payerId: lin,
          people: {quickMealSelfId: '我', lin: '小林'},
        ),
      );
    }
    await _launch(t, repo, openForm: false);
    await _show(t, find.text('午餐'));
    await _show(t, find.text('晚餐'));
    await _tap(t, find.text('全部聚餐紀錄'));
    final search = find.byType(TextField);
    await t.enterText(search, '晚餐');
    await t.pumpAndSettle();
    expect(_key('meal-history-lunch'), findsNothing);
    await _tap(t, _key('meal-history-dinner'));
    await _tap(t, find.text('編輯這餐'));
    await _show(t, _key('meal-title'));
    await t.enterText(_key('meal-title'), '');
    await _tap(t, _key('meal-day'));
    await t.tap(find.byIcon(Icons.chevron_left).last);
    await t.pumpAndSettle();
    await t.tap(find.text('30'));
    await t.tap(find.text('確定'));
    await t.pumpAndSettle();
    await _tap(t, _key('meal-save'));
    expect(find.textContaining('用餐日期'), findsWidgets);
    await t.tap(find.text('確認更新'));
    await t.pumpAndSettle();
    final meal = (await repo.load()).quickMeals.singleWhere(
      (m) => m.id == 'dinner',
    );
    expect(meal.title, isEmpty);
    expect(meal.mealDate, DateTime(2026, 11, 30));
    expect(meal.createdAt, day.toUtc());
    expect(meal.shareText, contains(shortDate(meal.mealDate)));
    expect(meal.shareText, isNot(contains('晚餐')));
  });

  testWidgets('寬版共用分攤與唯一儲存鈕，縮放、橫向鍵盤及大字切回單欄保留焦點和草稿', (t) async {
    const wide = Size(1000, 700);
    const me = quickMealSelfId;
    final repo = MemorySplitRepository();
    final lin = await repo.createFriend('小林');
    final chen = await repo.createFriend('小陳');
    final wu = await repo.createFriend('小吳');
    await _launch(t, repo, size: wide);
    addTearDown(t.view.resetViewInsets);
    final side = _key('meal-side-preview');
    final bill = _key('meal-amount');
    expect(t.getRect(side).left, greaterThan(t.getRect(bill).right));
    expect(t.getSize(bill).width, lessThanOrEqualTo(680));
    await _amount(t, '2196');
    for (final id in [me, lin, chen, wu]) {
      await _tap(t, _attendee(id));
    }
    await _tap(t, _payer(me));
    await _tap(t, find.text('新增付款人'));
    await _tap(t, _payer(lin));
    await _tap(t, _key('meal-confirm-payers'));
    await _cashAmount(t, 'payer', me, '600');
    await _cashAmount(t, 'payer', lin, '1600');
    await _tap(t, _key('meal-change-$chen'));
    expect(
      find.descendant(of: side, matching: _key('meal-share-$me')),
      findsOneWidget,
    );
    expect(find.text(r'NT$549'), findsAtLeastNWidgets(4));
    expect(_key('meal-preview'), findsNothing);
    await _show(t, bill);
    await t.showKeyboard(bill);
    final field = t.widget<TextField>(bill);
    const cursor = TextSelection.collapsed(offset: 2);
    field.controller!.selection = cursor;
    for (final (size, bottom, scale) in [
      (const Size(320, 540), 0.0, 1.6),
      (const Size(720, 360), 138.0, 1.0),
      (wide, 120.0, 1.0),
      (wide, 0.0, 1.6),
      (wide, 0.0, 1.0),
    ]) {
      t.view.physicalSize = size;
      t.view.viewInsets = FakeViewPadding(bottom: bottom);
      t.platformDispatcher.textScaleFactorTestValue = scale;
      await t.pumpAndSettle();
      expect(
        side,
        size == wide && bottom == 0 && scale == 1
            ? findsOneWidget
            : findsNothing,
      );
      expect(field.focusNode!.hasFocus, isTrue);
      expect(field.controller!.selection, cursor);
      expect(field.controller!.text, '2196');
      expect(t.takeException(), isNull);
    }
    t.view.physicalSize = const Size(720, 360);
    t.view.viewInsets = const FakeViewPadding(bottom: 138);
    await t.pumpAndSettle();
    expect(await _canSave(t), isTrue);
    expect(_key('meal-save'), findsOneWidget);
    await _tap(t, _key('meal-save'));
    final meal = (await repo.load()).quickMeals.single;
    expect(meal.shares.values, everyElement(54900));
    expect(meal.payments, {me: 60000, lin: 160000});
    expect(meal.changeReceived, {chen: 400});
    expect(t.takeException(), isNull);
  });

  testWidgets('空白或改回空白直接離開，臨時人取消後沒有未存餐次', (tester) async {
    final repo = MemorySplitRepository();
    await _launch(tester, repo);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _tap(tester, find.text('開始聚餐分帳'));
    await _amount(tester, '600');
    await _amount(tester, '');
    await _tap(tester, _key('meal-add-guest'));
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '阿明',
    );
    await _tap(tester, find.widgetWithText(FilledButton, '儲存'));
    await _tap(tester, find.widgetWithText(FilterChip, '阿明'));
    await _tap(tester, find.byType(BackButton));
    expect(find.text('這餐還沒儲存'), findsNothing);
    expect(find.text('開始聚餐分帳'), findsOneWidget);
    expect((await repo.load()).quickMeals, isEmpty);
  });

  testWidgets('收鍵盤不離開，系統與左上返回都保護未完成輸入，放棄不刪已存朋友', (tester) async {
    final repo = MemorySplitRepository();
    await _launch(tester, repo, size: const Size(320, 540), scale: 1.6);
    await _tap(tester, _key('meal-add-friend'));
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '小林',
    );
    await _tap(tester, find.widgetWithText(FilledButton, '儲存'));
    final id = (await repo.load()).friends.single.id;
    await _amount(tester, '21,96');
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    expect(find.text('這餐還沒儲存'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('這餐還沒儲存'), findsOneWidget);
    await _tap(tester, find.text('繼續填寫'));
    await _show(tester, _key('meal-amount'));
    expect(
      tester.widget<TextField>(_key('meal-amount')).controller!.text,
      '21,96',
    );
    await _amount(tester, '');
    await _tap(tester, _attendee(id));
    await _tap(tester, find.byType(BackButton));
    await _tap(tester, find.text('放棄這餐'));
    expect(find.text('開始聚餐分帳'), findsOneWidget);
    final data = await repo.load();
    expect(data.quickMeals, isEmpty);
    expect(data.friends.single.id, id);
    expect(tester.takeException(), isNull);
  });

  testWidgets('找零提示在門檻切換時淡入淡出，持續超付時更新數字不重播', (tester) async {
    final repo = MemorySplitRepository();
    const a = quickMealSelfId;
    final b = await repo.createFriend('小林');
    await _launch(tester, repo, size: const Size(520, 2200));
    await _amount(tester, '100');
    for (final id in [a, b]) {
      await _tap(tester, _attendee(id));
      if (id == b) await _tap(tester, find.text('新增付款人'));
      await _tap(tester, _payer(id));
      if (id == b) await _tap(tester, _key('meal-confirm-payers'));
    }
    await _cashAmount(tester, 'payer', a, '101');
    final heading = find.text('誰拿了找零？');
    expect(heading, findsNothing); // 另一位付款人的金額還沒填妥
    final input = _key('meal-payer-amount-$b');
    await tester.enterText(input, '1');
    await tester.pump();

    final amountDue = find.textContaining(RegExp(r'^找零 NT\$'));
    double opacity(Finder child) {
      final fade = find
          .ancestor(of: child, matching: find.byType(FadeTransition))
          .first;
      return tester.widget<FadeTransition>(fade).opacity.value;
    }

    expect(opacity(amountDue), 0);
    expect(opacity(heading), 0);
    await tester.pump(const Duration(milliseconds: 60));
    final partial = opacity(heading);
    expect(opacity(amountDue), closeTo(partial, .001));
    expect(partial, allOf(greaterThan(0), lessThan(1)));
    tester.testTextInput.enterText('2');
    await tester.pump();
    expect(find.text(r'找零 NT$3'), findsOneWidget);
    expect(opacity(heading), closeTo(partial, .001));
    expect(opacity(amountDue), closeTo(partial, .001));
    await tester.pump(const Duration(milliseconds: 100));
    expect(opacity(heading), 1);
    expect(opacity(amountDue), 1);
    tester.testTextInput.enterText('3');
    await tester.pump();
    expect(opacity(heading), 1);
    expect(opacity(amountDue), 1);
    expect(find.text(r'找零 NT$4'), findsOneWidget);

    final firstReceiver = _key('meal-change-$a');
    await _tap(tester, firstReceiver);
    await _tap(tester, _key('meal-change-$b'));
    final receiverInput = find.descendant(
      of: _key('meal-change-amount-$a'),
      matching: find.byType(EditableText),
    );
    expect(receiverInput, findsOneWidget);
    await tester.enterText(input, '');
    await tester.pump();
    expect(firstReceiver.hitTestable(), findsNothing);
    if (receiverInput.evaluate().isNotEmpty) {
      final node = tester.widget<EditableText>(receiverInput).focusNode;
      node.requestFocus();
      await tester.pump();
      expect(node.hasFocus, isFalse);
    }
    await tester.pump(const Duration(milliseconds: 80));
    expect(opacity(heading), allOf(greaterThan(0), lessThan(1)));
    expect(opacity(amountDue), closeTo(opacity(heading), .001));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.pump(const Duration(milliseconds: 16));
    expect(heading, findsNothing);
    expect(find.text(r'找零 NT$4'), findsNothing);
  });

  testWidgets('減少動態效果時找零提示在同一幀切換', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final repo = MemorySplitRepository();
    const a = quickMealSelfId;
    final b = await repo.createFriend('小林');
    await _launch(tester, repo, size: const Size(520, 2200));
    await _amount(tester, '100');
    for (final id in [a, b]) {
      await _tap(tester, _attendee(id));
      if (id == b) await _tap(tester, find.text('新增付款人'));
      await _tap(tester, _payer(id));
      if (id == b) await _tap(tester, _key('meal-confirm-payers'));
    }
    await _cashAmount(tester, 'payer', a, '50');
    final input = _key('meal-payer-amount-$b');
    await tester.enterText(input, '51');
    await tester.pump();
    final heading = find.text('誰拿了找零？');
    expect(heading, findsOneWidget);
    final fades = find.ancestor(
      of: heading,
      matching: find.byType(FadeTransition),
    );
    for (final fade in tester.widgetList<FadeTransition>(fades)) {
      expect(fade.opacity.value, 1);
    }
    tester.testTextInput.enterText('50');
    await tester.pump();
    expect(heading, findsNothing);
    expect(find.text('金額剛好，無須找零'), findsOneWidget);
  });

  testWidgets('窄螢幕大字與鍵盤下可完成交付、找零並查看本人應收', (tester) async {
    final repo = MemorySplitRepository();
    final b = await repo.createFriend('小林');
    final c = await repo.createFriend('小安');
    final d = await repo.createFriend('小晴');
    await _launch(tester, repo, size: const Size(320, 540), scale: 1.6);
    await _amount(tester, '2196');
    for (final id in [quickMealSelfId, b, c, d]) {
      await _tap(tester, _attendee(id));
    }
    await _tap(tester, _payer(quickMealSelfId));
    await _tap(tester, find.text('新增付款人'));
    await _tap(tester, _payer(b));
    await _tap(tester, _key('meal-confirm-payers'));
    tester.view.viewInsets = const FakeViewPadding(bottom: 220);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    for (final (id, amount) in [(quickMealSelfId, '600'), (b, '1600')]) {
      final field = _key('meal-payer-amount-$id');
      await _show(tester, field);
      expect(field.hitTestable(), findsOneWidget);
      await tester.tap(field);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
      tester.testTextInput.enterText(amount);
      await tester.pumpAndSettle();
      final floatingLabel = find.descendant(
        of: field,
        matching: find.textContaining('交給店家多少'),
      );
      final transition = find
          .ancestor(of: field, matching: find.byType(SizeTransition))
          .first;
      expect(
        tester.getTopLeft(floatingLabel).dy,
        greaterThanOrEqualTo(tester.getTopLeft(transition).dy),
      );
    }
    await _show(tester, find.text(r'找零 NT$4'));
    await _tap(tester, _key('meal-change-$b'));
    await _show(tester, find.text(r'小林拿到 NT$4'));
    await _show(tester, _key('meal-change-$b'));
    final receiver = tester.getSemantics(_key('meal-change-$b'));
    expect(receiver.label, contains('小林'));
    expect(
      tester.getSize(_key('meal-change-$b')).height,
      greaterThanOrEqualTo(48),
    );
    expect(await _canSave(tester), isTrue);
    expect(
      find.ancestor(of: _key('meal-save'), matching: find.byType(ListView)),
      findsOneWidget,
    );
    await _tap(tester, _key('meal-save'));
    await _show(tester, find.text(r'這餐你應收 NT$51'));
    expect((await repo.load()).quickMeals.single.changeReceived, {b: 400});
    expect(tester.takeException(), isNull);
  });

  testWidgets('新使用者可在首頁直接用臨時參與者完成一餐並從最近聚餐返回', (tester) async {
    final repo = MemorySplitRepository();
    await _launch(tester, repo, openForm: false);
    expect(
      find.widgetWithText(FilledButton, '開始聚餐分帳').hitTestable(),
      findsOneWidget,
    );
    expect(find.text('不用建群組，也能先算這一餐。'), findsOneWidget);
    await _tap(tester, find.text('開始聚餐分帳'));
    final amount = _key('meal-amount');
    expect(find.text('帶入上次出席者'), findsNothing);
    expect(
      tester.getTopLeft(amount).dy,
      lessThan(tester.getTopLeft(_attendee(quickMealSelfId)).dy),
    );
    expect(
      tester.widget<FilterChip>(_attendee(quickMealSelfId)).selected,
      isFalse,
    );
    expect(await _canSave(tester), isFalse);
    await _show(tester, _key('meal-missing'));
    expect(tester.widget<Text>(_key('meal-missing')).data, '請輸入有效的帳單總額｜前往帳單');
    await _amount(tester, '1200');
    await _tap(tester, _attendee(quickMealSelfId));
    await _tap(tester, _key('meal-add-guest'));
    final input = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(input, '小林、小安、小晴');
    await _tap(tester, find.widgetWithText(FilledButton, '儲存'));
    final guestPayer = find.widgetWithText(CheckboxListTile, '小林');
    expect(tester.widget<CheckboxListTile>(guestPayer).value, isFalse);
    await _show(tester, _key('meal-missing'));
    expect(tester.widget<Text>(_key('meal-missing')).data, '請選擇付款人｜前往付款');
    await _tap(tester, guestPayer);
    await _tap(tester, find.text('儲存並看分帳結果'));
    expect(find.text('已儲存').hitTestable(), findsOneWidget);
    expect(find.textContaining('已付款'), findsNothing);
    expect(find.text(r'你要轉給小林 NT$300').hitTestable(), findsOneWidget);
    final data = await repo.load();
    expect(data.groups, isEmpty);
    expect(data.friends, isEmpty);
    final meal = data.quickMeals.single;
    expect(meal.total, 120000);
    expect(meal.people.values, unorderedEquals(['我', '小林', '小安', '小晴']));
    expect(meal.transfers.length, 3);
    await _tap(tester, find.byType(BackButton));
    final recent = _key('meal-history-${meal.id}');
    await _show(tester, recent);
    expect(
      find.descendant(of: recent, matching: find.textContaining('已儲存')),
      findsOneWidget,
    );
    await _tap(tester, recent);
    expect(find.text(r'你要轉給小林 NT$300'), findsOneWidget);
    expect(find.text('已儲存'), findsOneWidget);
    await _tap(tester, find.byType(BackButton));
    await _tap(tester, find.text('開始聚餐分帳'));
    expect(find.text('小林'), findsNothing);
    expect(tester.widget<TextField>(amount).controller!.text, isEmpty);
    expect(
      tester.widget<FilterChip>(_attendee(quickMealSelfId)).selected,
      isFalse,
    );
    expect(find.byType(CheckboxListTile), findsNothing);
  });

  testWidgets('同日同額依本人 ID 篩出席，與日期搜尋合併，開啟及右滑都對應原餐', (t) async {
    final repo = MemorySplitRepository();
    await repo.setAppearance(AppAppearance.dark);
    await repo.setDefaultName('小林');
    final lin = await repo.createFriend('小林');
    final an = await repo.createFriend('小安');
    final now = DateTime.now();
    Future<void> add(String id, String person, DateTime date, int amount) =>
        repo.saveQuickMeal(
          QuickMeal(
            id: id,
            title: id,
            createdAt: now,
            mealDate: date,
            total: amount,
            people: {person: '小林', an: '小安'},
            payments: {person: amount ~/ 2, an: amount ~/ 2},
          ),
        );
    await add('午餐', quickMealSelfId, now, 60000);
    await add('晚餐', lin, now, 60000);
    await add('上月', lin, DateTime(now.year, now.month, 0), 60000);
    await add('其他金額', lin, now, 80000);
    await _launch(
      t,
      repo,
      size: const Size(320, 540),
      scale: 1.6,
      openForm: false,
    );
    await _tap(t, find.text('全部聚餐紀錄'));
    Finder row(String id) => _key('meal-history-$id');
    Future<void> selected(String label) async {
      final chip = find.widgetWithText(ChoiceChip, label);
      await _show(t, chip);
      expect(t.widget<ChoiceChip>(chip).selected, isTrue);
    }

    await selected('全部');
    await _show(t, find.byType(TextField));
    await t.enterText(find.byType(TextField), '600');
    await t.pumpAndSettle();
    await _tap(t, find.text('本月'));
    await _tap(t, find.text('我有參與'));
    await _show(t, row('午餐'));
    expect(row('晚餐'), findsNothing);
    await _tap(t, row('午餐'));
    expect(find.text('這餐你不用轉帳'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await selected('我有參與');
    await selected('本月');
    await _tap(t, find.text('我未參與'));
    await _show(t, row('晚餐'));
    for (final id in ['午餐', '上月', '其他金額']) {
      expect(row(id), findsNothing);
    }
    await t.drag(row('晚餐'), const Offset(240, 0));
    await t.pumpAndSettle();
    await _tap(t, find.text('刪除').hitTestable());
    expect(
      find.descendant(of: find.byType(AlertDialog), matching: find.text('晚餐')),
      findsOneWidget,
    );
    await _tap(t, find.text('取消'));
    await _tap(t, row('晚餐'));
    expect(find.text('你未參與這餐'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await _show(t, find.byType(TextField));
    await t.enterText(find.byType(TextField), '找不到的名字');
    await t.pumpAndSettle();
    await _tap(t, find.text('清除篩選'));
    await selected('全部日期');
    await selected('全部');
    await _show(t, find.byType(TextField));
    expect(
      t.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    for (final id in ['午餐', '晚餐', '上月', '其他金額']) {
      await _show(t, row(id));
    }
    expect((await repo.load()).quickMeals, hasLength(4));
    expect(t.takeException(), isNull);
  });

  testWidgets('完整紀錄依歷史姓名、臨時名字、整桌金額及本地日期篩選，返回保留位置', (tester) async {
    final repo = MemorySplitRepository();
    final friend = await repo.createFriend('阿明');
    final now = DateTime.now();
    Future<void> add(String id, DateTime date, int amount) =>
        repo.saveQuickMeal(
          QuickMeal(
            id: id,
            createdAt: date.toUtc(),
            total: amount,
            payerId: quickMealSelfId,
            people: {
              quickMealSelfId: '我',
              friend: '阿明',
              quickMealGuestId(id, 1): '臨時小林',
            },
          ),
        );
    await add('lastMonth', DateTime(now.year, now.month, 0), 71000);
    await add('day7', DateTime(now.year, now.month, now.day - 6), 81000);
    await add(
      'day8',
      DateTime(now.year, now.month, now.day - 7, 23, 59),
      82000,
    );
    for (var i = 0; i < 18; i++) {
      await add('recent$i', now.subtract(Duration(microseconds: i)), 219600);
    }
    await repo.renameFriend(friend, '新名字');
    await _launch(tester, repo, openForm: false);
    expect(find.text('搜尋朋友或金額'), findsNothing);
    await _tap(tester, find.text('全部聚餐紀錄'));
    final field = find.byType(TextField);
    Future<void> search(String query) async {
      await _show(tester, field);
      await tester.enterText(field, query);
      await tester.pumpAndSettle();
    }

    final first = _key('meal-history-recent0');
    for (final q in ['2,196', '2196', '阿明', '臨時小林']) {
      await search(q);
      expect(first, findsOneWidget);
    }
    await search('新名字');
    expect(find.text('找不到符合的聚餐'), findsOneWidget);
    await _tap(tester, find.text('清除篩選'));
    await _tap(tester, find.text('最近 7 天'));
    await search('810');
    expect(_key('meal-history-day7'), findsOneWidget);
    await search('820');
    expect(find.text('清除篩選'), findsOneWidget);
    await _tap(tester, find.text('本月'));
    await search('710');
    expect(find.text('清除篩選'), findsOneWidget);
    await search('2,196');
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.tap(first);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    final target = _key('meal-history-recent12');
    await _show(tester, target);
    final position = Scrollable.of(tester.element(target)).position;
    final before = position.pixels;
    expect(before, greaterThan(0));
    await tester.tap(target);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(position.pixels, closeTo(before, 1));
    expect(target.hitTestable(), findsOneWidget);
    position.jumpTo(0);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, '2,196');
    expect(
      tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '本月')).selected,
      isTrue,
    );
  });

  testWidgets('付款教學返回同一份草稿，不儲存或完成首頁教學', (tester) async {
    final repo = MemorySplitRepository();
    final friend = await repo.createFriend('小林');
    await _launch(tester, repo, size: const Size(320, 540), scale: 1.6);
    await _amount(tester, '2,196');
    for (final id in [quickMealSelfId, friend]) {
      await _tap(tester, _attendee(id));
    }
    await _tap(tester, _payer(friend));
    await _tap(tester, find.text('多人付與找零怎麼填？'));
    expect(find.textContaining(r'找零 NT$4'), findsOneWidget);
    expect(find.textContaining('小安沒有先付'), findsOneWidget);
    await _tap(tester, find.text('回到這餐'));
    await _show(tester, _payer(friend));
    expect(tester.widget<CheckboxListTile>(_payer(friend)).value, isTrue);
    await _show(tester, _key('meal-amount'));
    expect(
      tester.widget<TextField>(_key('meal-amount')).controller!.text,
      '2,196',
    );
    final data = await repo.load();
    expect(data.quickMeals, isEmpty);
    expect(data.friends, hasLength(1));
    expect(data.hasSeenExampleResult, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('首頁顯示最近三餐，完整紀錄可回看更早的餐次，常用朋友依最近出席排序', (tester) async {
    final repo = MemorySplitRepository();
    final first = await repo.createFriend('阿安');
    final recent = await repo.createFriend('小晴');
    final never = await repo.createFriend('大文');
    final names = (await repo.load()).quickMealPeople;
    for (var day = 1; day <= 4; day++) {
      final friend = day == 3 ? first : recent;
      await repo.saveQuickMeal(
        QuickMeal(
          id: '餐$day',
          createdAt: DateTime.utc(2026, 11, day),
          total: day * 10000,
          payerId: friend,
          people: {quickMealSelfId: '我', friend: names[friend]!},
        ),
      );
    }
    await _launch(tester, repo, openForm: false);
    expect(_key('meal-history-餐4'), findsOneWidget);
    expect(_key('meal-history-餐3'), findsOneWidget);
    expect(_key('meal-history-餐2'), findsOneWidget);
    expect(_key('meal-history-餐1'), findsNothing);
    await _tap(tester, find.text('全部聚餐紀錄'));
    await _tap(tester, _key('meal-history-餐1'));
    expect(find.text(r'你要轉給小晴 NT$50'), findsOneWidget);
    await _tap(tester, find.byType(BackButton));
    expect(find.text('聚餐紀錄'), findsOneWidget);
    await _tap(tester, find.byType(BackButton));
    await _tap(tester, find.text('開始聚餐分帳'));
    final friends = tester
        .widgetList<FilterChip>(find.byType(FilterChip))
        .toList();
    final ids = friends.map((chip) => chip.key).toList();
    expect(
      ids.indexOf(ValueKey('meal-attendee-$recent')),
      lessThan(ids.indexOf(ValueKey('meal-attendee-$first'))),
    );
    expect(
      ids.indexOf(ValueKey('meal-attendee-$first')),
      lessThan(ids.indexOf(ValueKey('meal-attendee-$never'))),
    );
    expect(friends.any((chip) => chip.selected), isFalse);
    expect(find.byType(CheckboxListTile), findsNothing);
  });

  testWidgets('最近一餐全是封存朋友和臨時參與者，不會回頭帶入更早的一餐', (tester) async {
    final repo = MemorySplitRepository();
    final archived = await repo.createFriend('前同事');
    final other = await repo.createFriend('前同事');
    await repo.saveQuickMeal(
      QuickMeal(
        id: 'older',
        createdAt: DateTime.utc(2026, 2),
        total: 80000,
        payerId: other,
        people: {quickMealSelfId: '我', other: '前同事'},
      ),
    );
    // 最後儲存的是補登的舊餐。帶入名單依儲存順序，與歷史的用餐日排序分開。
    await repo.saveQuickMeal(
      QuickMeal(
        id: 'recent',
        createdAt: DateTime.utc(2026, 3),
        mealDate: DateTime(2026, 1),
        total: 60000,
        payerId: archived,
        people: {archived: '前同事', quickMealGuestId('recent', 1): '我'},
      ),
    );
    await repo.archiveFriend(archived);
    expect((await repo.load()).quickMeals.first.id, 'older');
    await _launch(tester, repo);
    expect(find.text('帶入上次出席者'), findsNothing);
    expect(tester.widget<FilterChip>(_attendee(other)).selected, isFalse);
  });

  testWidgets('只篩未選常用朋友，帶入四人再加同名第五人後清除搜尋，付款及找零仍保留', (tester) async {
    final repo = MemorySplitRepository();
    const me = quickMealSelfId;
    final lin = await repo.createFriend('小林');
    final chen = await repo.createFriend('小陳');
    final wu = await repo.createFriend('小吳');
    final one = await repo.createFriend('阿明');
    final two = await repo.createFriend('阿明');
    final other = await repo.createFriend('阿安');
    await repo.saveQuickMeal(
      QuickMeal(
        id: 'last',
        createdAt: DateTime.utc(2020),
        total: 90000,
        payerId: wu,
        people: {me: '我', lin: '小林', chen: '小陳', wu: '小吳'},
      ),
    );
    await _launch(tester, repo, size: const Size(320, 540), scale: 1.6);
    await _tap(tester, find.text('帶入上次出席者'));
    expect(find.text('已選 4 人'), findsOneWidget);
    await _amount(tester, '2196');
    await _tap(tester, _payer(me));
    await _tap(tester, find.text('新增付款人'));
    await _tap(tester, _payer(lin));
    await _tap(tester, _key('meal-confirm-payers'));
    await _cashAmount(tester, 'payer', me, '600');
    await _cashAmount(tester, 'payer', lin, '1600');
    await _tap(tester, _key('meal-change-$chen'));
    await _tap(tester, find.byTooltip('搜尋常用朋友'));
    final search = _key('meal-friend-search');
    await _show(tester, search);
    await tester.enterText(search, ' 明 ');
    await tester.pumpAndSettle();
    expect(_attendee(other), findsNothing);
    expect(_attendee(one), findsOneWidget);
    expect(_attendee(two), findsOneWidget);
    expect(tester.widget<FilterChip>(_attendee(chen)).selected, isTrue);
    await _tap(tester, _attendee(two));
    await _show(tester, search);
    await tester.enterText(search, '沒來的人');
    await tester.pumpAndSettle();
    expect(find.textContaining('沒有符合的未選朋友'), findsOneWidget);
    expect(tester.widget<FilterChip>(_attendee(two)).selected, isTrue);
    expect(_attendee(one), findsNothing);
    await _tap(tester, find.byTooltip('清除搜尋'));
    expect(find.text('已選 5 人'), findsOneWidget);
    expect(tester.widget<FilterChip>(_attendee(one)).selected, isFalse);
    expect(tester.widget<FilterChip>(_attendee(other)).selected, isFalse);
    await _tap(tester, find.byTooltip('收合搜尋'));
    expect(search, findsNothing);
    await _tap(tester, _key('meal-save'));
    final data = await repo.load();
    expect(data.friends, hasLength(6));
    final saved = data.quickMeals.first;
    expect(saved.people.keys, unorderedEquals([me, lin, chen, wu, two]));
    expect(saved.payments, {me: 60000, lin: 160000});
    expect(saved.changeReceived, {chen: 400});
    expect(tester.takeException(), isNull);
  });

  testWidgets('搜尋本身不算草稿，自己與可重新加入的臨時人選不受篩選影響', (tester) async {
    final repo = MemorySplitRepository();
    await repo.createFriend('小林');
    await _launch(tester, repo);
    await _tap(tester, _key('meal-add-guest'));
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '小安',
    );
    await _tap(tester, find.widgetWithText(FilledButton, '儲存'));
    final guest = find.widgetWithText(FilterChip, '小安');
    await _tap(tester, guest);
    await _tap(tester, find.byTooltip('搜尋常用朋友'));
    await tester.enterText(_key('meal-friend-search'), '不存在');
    await tester.pumpAndSettle();
    expect(guest, findsOneWidget);
    expect(_attendee(quickMealSelfId), findsOneWidget);
    await _tap(tester, find.byType(BackButton));
    expect(find.text('開始聚餐分帳'), findsOneWidget);
    expect((await repo.load()).quickMeals, isEmpty);
  });

  testWidgets('帶入四人後移除付款人，再只加入這餐，原付款金額保留且下次略過臨時朋友', (tester) async {
    final repo = MemorySplitRepository();
    const me = quickMealSelfId;
    final lin = await repo.createFriend('小林');
    final chen = await repo.createFriend('小陳');
    final wu = await repo.createFriend('小吳');
    await repo.saveQuickMeal(
      QuickMeal(
        id: 'last',
        createdAt: DateTime.utc(2020),
        total: 90000,
        payerId: wu,
        people: {me: '我', lin: '小林', chen: '小陳', wu: '小吳'},
      ),
    );
    await _launch(tester, repo);
    expect(find.text('已選 0 人'), findsOneWidget);
    await _tap(tester, find.text('帶入上次出席者'));
    expect(find.text('已選 4 人'), findsOneWidget);
    await _amount(tester, '2196');
    await _tap(tester, _payer(me));
    await _tap(tester, find.text('新增付款人'));
    for (final id in [lin, wu]) {
      await _tap(tester, _payer(id));
      expect(_key('meal-payer-amount-$id'), findsNothing);
    }
    await _tap(tester, _key('meal-confirm-payers'));
    await _cashAmount(tester, 'payer', me, '600');
    await _cashAmount(tester, 'payer', lin, '1596');
    await _cashAmount(tester, 'payer', wu, '100');
    await _show(tester, _attendee(wu));
    expect(tester.getSize(_attendee(wu)).height, greaterThanOrEqualTo(48));
    await _tap(tester, find.bySemanticsLabel('移除出席者小吳'));
    expect(find.textContaining('移除後剛好付清'), findsOneWidget);
    await _tap(tester, find.text('確認移除'));
    expect(find.text('已選 3 人'), findsOneWidget);
    expect(find.textContaining('已新增 4 位出席者'), findsNothing);
    expect(find.text('帶入上次出席者'), findsNothing);
    expect(
      tester.getBottomLeft(_attendee(chen)).dy,
      lessThan(tester.getTopLeft(_attendee(wu)).dy),
    );
    await _tap(tester, find.text('只加入這餐'));
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '小吳',
    );
    await _tap(tester, find.widgetWithText(FilledButton, '儲存'));
    expect(find.text('已選 4 人'), findsOneWidget);
    expect(tester.widget<FilterChip>(_attendee(wu)).selected, isFalse);
    expect(await _canSave(tester), isTrue);
    await _tap(tester, _key('meal-save'));
    final data = await repo.load();
    final meal = data.quickMeals.first;
    final guest = meal.people.keys.singleWhere(
      (id) => !data.quickMealPeople.containsKey(id),
    );
    expect(meal.people[guest], contains('小吳'));
    expect(meal.people.keys, unorderedEquals([me, lin, chen, guest]));
    expect(meal.payments, {me: 60000, lin: 159600});
    expect(meal.shares.values, everyElement(54900));
    expect(data.friends, hasLength(3));
    await _tap(tester, find.byType(BackButton));
    await _tap(tester, find.text('開始聚餐分帳'));
    await _tap(tester, find.text('帶入上次出席者'));
    expect(find.text('已選 3 人'), findsOneWidget);
    expect(find.textContaining('略過 1 位'), findsOneWidget);
    expect(_attendee(guest), findsNothing);
    expect(tester.widget<FilterChip>(_attendee(wu)).selected, isFalse);
  });

  testWidgets('窄螢幕大字與鍵盤開啟時能移除長姓名，再加回同一人', (tester) async {
    final repo = MemorySplitRepository();
    const name = '很長的名字用來確認出席名單可以換行';
    final id = await repo.createFriend(name);
    await _launch(tester, repo, size: const Size(320, 540), scale: 1.6);
    await _amount(tester, '2196');
    addTearDown(tester.view.resetViewInsets);
    tester.view.viewInsets = const FakeViewPadding(bottom: 200);
    await tester.pumpAndSettle();
    await _tap(tester, _attendee(id));
    await _show(tester, _attendee(id));
    expect(find.bySemanticsLabel('移除出席者$name'), findsOneWidget);
    final label = find.descendant(of: _attendee(id), matching: find.text(name));
    expect(tester.getSize(label).height, greaterThan(40));
    await _tap(tester, _attendee(id));
    expect(tester.widget<FilterChip>(_attendee(id)).selected, isFalse);
    await _tap(tester, _attendee(id));
    expect(tester.widget<FilterChip>(_attendee(id)).selected, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('只帶入最近一餐中仍可用的 ID，略過無效出席者並保持金額與付款人空白', (tester) async {
    final repo = MemorySplitRepository();
    final lin = await repo.createFriend('小林');
    final namesake = await repo.createFriend('小林');
    final archived = await repo.createFriend('小秦');
    final guest = quickMealGuestId('recent', 1);
    await repo.saveQuickMeal(
      QuickMeal(
        id: 'older',
        createdAt: DateTime.utc(2026, 2),
        total: 90000,
        payerId: namesake,
        people: {quickMealSelfId: '我', namesake: '小林'},
      ),
    );
    await repo.saveQuickMeal(
      QuickMeal(
        id: 'recent',
        createdAt: DateTime.utc(2026, 3),
        total: 40000,
        payerId: lin,
        people: {
          quickMealSelfId: '舊稱呼',
          lin: '小林',
          archived: '小秦',
          guest: '臨時小林',
        },
      ),
    );
    await repo.archiveFriend(archived);
    await _launch(tester, repo, size: const Size(320, 700), scale: 1.6);
    final repeat = find.text('帶入上次出席者');
    final heading = find.text('這餐有哪些人？');
    await _show(tester, heading);
    expect(
      tester.getTopLeft(repeat).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(heading).dy),
    );
    expect(
      tester
          .widgetList<FilterChip>(find.byType(FilterChip))
          .where((c) => c.selected),
      isEmpty,
    );
    await _tap(tester, repeat);
    expect(find.textContaining('已新增 2 位出席者'), findsOneWidget);
    expect(find.textContaining('手動補上'), findsOneWidget);
    expect(
      tester.widget<FilterChip>(_attendee(quickMealSelfId)).selected,
      isTrue,
    );
    expect(tester.widget<FilterChip>(_attendee(lin)).selected, isTrue);
    expect(tester.widget<FilterChip>(_attendee(namesake)).selected, isFalse);
    expect(_attendee(archived), findsNothing);
    expect(_attendee(guest), findsNothing);
    await _show(tester, _payer(lin));
    expect(
      tester
          .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
          .where((box) => box.value == true),
      isEmpty,
    );
    await _show(tester, _key('meal-amount'));
    expect(
      tester.widget<TextField>(_key('meal-amount')).controller!.text,
      isEmpty,
    );
    await _tap(tester, _attendee(lin));
    expect(tester.widget<FilterChip>(_attendee(lin)).selected, isFalse);
    expect(repeat, findsNothing);
    expect((await repo.load()).quickMeals, hasLength(2));
    await _tap(tester, find.byType(BackButton));
    await _tap(tester, find.text('放棄這餐'));
    await _tap(tester, find.text('開始聚餐分帳'));
    expect(repeat, findsOneWidget);
    expect(tester.widget<FilterChip>(_attendee(lin)).selected, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('帶入時保留手動勾選、金額和本餐付款人，重疊的人只算一次', (tester) async {
    final repo = MemorySplitRepository();
    final previousPayer = await repo.createFriend('小林');
    final thisPayer = await repo.createFriend('小方');
    await repo.saveQuickMeal(
      QuickMeal(
        id: 'recent',
        createdAt: DateTime.utc(2026, 3),
        total: 60000,
        payerId: previousPayer,
        people: {quickMealSelfId: '我', previousPayer: '小林'},
      ),
    );
    await _launch(tester, repo);
    await _amount(tester, '193.45');
    await _tap(tester, _attendee(quickMealSelfId));
    await _tap(tester, _attendee(thisPayer));
    await _tap(tester, _payer(thisPayer));
    await _tap(tester, find.text('帶入上次出席者'));
    expect(find.textContaining('已新增 1 位出席者'), findsOneWidget);
    expect(find.textContaining('手動補上'), findsNothing);
    expect(
      tester.widget<TextField>(_key('meal-amount')).controller!.text,
      '193.45',
    );
    await _tap(tester, find.text('新增付款人'));
    for (final id in [quickMealSelfId, previousPayer, thisPayer]) {
      expect(tester.widget<FilterChip>(_attendee(id)).selected, isTrue);
      expect(
        tester.widget<CheckboxListTile>(_payer(id)).value,
        id == thisPayer,
      );
    }
    expect(find.byType(CheckboxListTile), findsNWidgets(3));
    await _tap(tester, _attendee(thisPayer));
    await _tap(tester, find.text('確認移除'));
    expect(_payer(thisPayer), findsNothing);
    expect(find.text('原付款人已取消出席，請重新選擇付款人。'), findsOneWidget);
    expect(await _canSave(tester), isFalse);
  });

  testWidgets('快速聚餐只有本人應付時顯示轉帳入口，設定或取消後返回同一餐', (tester) async {
    final repo = MemorySplitRepository();
    final lin = await repo.createFriend('小林');
    final an = await repo.createFriend('小安');
    const bank = MethodChannel('split_together/bank_launcher');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(bank, (call) async {
      calls.add(call);
      return switch (call.method) {
        'openApp' => call.arguments == 'com.chinatrust.mobilebank',
        _ => null,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(bank, null));

    await _launch(tester, repo);
    await _saveMeal(tester, [quickMealSelfId, lin, an], lin);
    final open = _key('meal-bank-open');
    expect(find.text(r'你要轉給小林 NT$300'), findsOneWidget);
    expect(find.text('尚未儲存收款帳號'), findsOneWidget);
    await _show(tester, open);
    expect(find.widgetWithText(FilledButton, '選擇我的轉帳 App'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '分享分帳清單'), findsNothing);
    expect(_key('meal-bank-copy-account'), findsNothing);
    final saved = (await repo.load()).quickMeals.single;

    await _tap(tester, open);
    expect(find.text('選擇轉帳銀行'), findsOneWidget);
    await _tap(tester, find.byType(BackButton));
    expect(find.text('聚餐分帳結果'), findsOneWidget);
    expect((await repo.load()).bankApp, isNull);

    await _tap(tester, open);
    await _tap(tester, find.text('中國信託行動銀行'));
    expect(find.text('聚餐分帳結果'), findsOneWidget);
    expect(
      find.widgetWithText(FilledButton, '開啟我的中國信託行動銀行 App'),
      findsOneWidget,
    );
    expect(calls, isEmpty);
    await _tap(tester, open);
    expect(
      calls
          .where((call) => call.method == 'openApp')
          .map((call) => call.arguments),
      ['com.chinatrust.mobilebank'],
    );
    await _tap(tester, find.text('切換我的銀行'));
    await _tap(tester, find.text('行動郵局'));
    expect(calls, hasLength(1));
    await _tap(tester, open);
    expect(find.textContaining('無法開啟指定'), findsOneWidget);
    expect(calls.last.arguments, 'tw.gov.post.mpost');
    expect(find.text('切換銀行'), findsOneWidget);
    await _tap(tester, find.text('查看轉帳資訊'));
    expect(find.text(r'轉給小林 NT$300'), findsOneWidget);
    expect(calls.map((c) => c.method), ['openApp', 'openApp']);
    expect((await repo.load()).quickMeals.single.sameContents(saved), isTrue);
    await _tap(
      tester,
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('複製姓名與金額'),
      ),
    );
    expect(calls.map((c) => c.method), [
      'openApp',
      'openApp',
      'copyTransferInfo',
    ]);
    expect(calls.last.arguments, r'轉給小林 NT$300');
    expect((await repo.load()).bankApp?.id, 'tw.gov.post.mpost');

    final data = await repo.load();
    expect(data.quickMeals.single.id, saved.id);
    expect(data.quickMeals.single.shares, saved.shares);
    expect(data.groups, isEmpty);
  });

  testWidgets('本人收款或未出席時不顯示快速聚餐的轉帳入口', (tester) async {
    final repo = MemorySplitRepository();
    final lin = await repo.createFriend('小林');
    final an = await repo.createFriend('小安');
    await _launch(tester, repo);
    await _saveMeal(tester, [quickMealSelfId, lin, an], quickMealSelfId);
    expect(_key('meal-bank-open'), findsNothing);
    expect(_key('meal-bank-copy-account'), findsNothing);

    await _tap(tester, find.byType(BackButton));
    await _tap(tester, find.text('開始聚餐分帳'));
    await _saveMeal(tester, [lin, an], lin);
    expect(_key('meal-bank-open'), findsNothing);
    expect(_key('meal-bank-copy-account'), findsNothing);
    expect((await repo.load()).quickMeals.length, 2);
  });

  testWidgets('快速聚餐收款帳號只遮罩顯示或明確複製，不進分享、不預填', (tester) async {
    final repo = MemorySplitRepository();
    final lin = await repo.createFriend('小林');
    const account = '000123456789';
    const bankChoice = BankAppChoice(
      id: 'tw.com.taishinbank.mobile',
      label: '台新行動銀行',
    );
    await repo.setFriendAccount(lin, '822', account);
    await repo.setBankApp(bankChoice);
    const bank = MethodChannel('split_together/bank_launcher');
    const share = MethodChannel('split_together/meal_share');
    final messenger = tester.binding.defaultBinaryMessenger;
    final bankCalls = <MethodCall>[];
    final sharing = <String>[];
    messenger.setMockMethodCallHandler(bank, (call) async {
      bankCalls.add(call);
      return call.method == 'openApp' ? true : null;
    });
    messenger.setMockMethodCallHandler(share, (call) async {
      sharing.add(call.arguments as String);
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(bank, null);
      messenger.setMockMethodCallHandler(share, null);
    });

    await _launch(tester, repo);
    await _saveMeal(tester, [quickMealSelfId, lin], lin);
    await _show(tester, _key('meal-bank-copy-account'));
    expect(find.text('822 中國信託 · 末四碼 6789'), findsOneWidget);
    expect(find.textContaining(account), findsNothing);
    expect(bankCalls, isEmpty);
    await _tap(tester, _key('meal-share-list'));
    expect(sharing, isEmpty);
    expect(find.textContaining(account), findsNothing);
    await _tap(tester, find.text('開啟系統分享'));
    expect(sharing.single, contains('我 → 小林'));
    expect(sharing.single, isNot(contains('6789')));
    expect(sharing.single, isNot(contains(account)));
    expect(bankCalls, isEmpty);

    await _tap(tester, _key('meal-bank-open'));
    await _tap(tester, _key('meal-bank-copy-account'));
    expect(bankCalls.map((call) => (call.method, call.arguments)), [
      ('openApp', bankChoice.id),
      ('copyAccount', account),
    ]);
    await _tap(tester, find.text('複製小林的轉帳資訊'));
    expect(bankCalls.last.method, 'copyTransferInfo');
    expect(bankCalls.last.arguments, contains('822 中國信託 $account'));
    expect(bankCalls.last.arguments, contains(r'轉給小林 NT$450'));
    expect(find.textContaining(account), findsNothing);
    expect((await repo.load()).quickMeals.length, 1);
    expect((await repo.load()).groups, isEmpty);
  });

  testWidgets('空帳本可直接新增朋友，需選滿兩人與付款人，取消付款人後須重新選擇', (tester) async {
    final repo = MemorySplitRepository();
    await _launch(tester, repo);
    expect(
      tester.widget<FilterChip>(_attendee(quickMealSelfId)).selected,
      isFalse,
    );
    await _tap(tester, _key('meal-add-friend'));
    final name = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(name, '小林');
    await _tap(tester, find.widgetWithText(FilledButton, '儲存'));
    final lin = (await repo.load()).friends.single.id;
    expect(tester.widget<FilterChip>(_attendee(lin)).selected, isFalse);
    await _tap(tester, _attendee(lin));
    await _amount(tester, '90');
    expect(await _canSave(tester), isFalse);
    await _tap(tester, _attendee(quickMealSelfId));
    expect(await _canSave(tester), isFalse);
    await _tap(tester, _payer(lin));
    expect(await _canSave(tester), isTrue);
    await _tap(tester, _attendee(lin));
    await _tap(tester, find.text('確認移除'));
    expect(_payer(lin), findsNothing);
    await _show(tester, find.text('原付款人已取消出席，請重新選擇付款人。'));
    await _tap(tester, _attendee(lin));
    expect(tester.widget<CheckboxListTile>(_payer(lin)).value, isFalse);
    expect(await _canSave(tester), isFalse);
    await _tap(tester, _payer(quickMealSelfId));
    for (final invalid in ['0', '-1', '1.001', '']) {
      await _amount(tester, invalid);
      expect(await _canSave(tester), isFalse, reason: invalid);
    }
    final data = await repo.load();
    expect(data.quickMeals, isEmpty);
    expect(data.groups, isEmpty);
  });

  testWidgets('一位付款人自動付全額；多人交付需為有效金額且足額，剛好時可直接儲存', (tester) async {
    final repo = MemorySplitRepository();
    const a = quickMealSelfId;
    final b = await repo.createFriend('阿碩');
    final c = await repo.createFriend('阿文');
    await _launch(tester, repo);
    await _amount(tester, '600.25');
    for (final id in [a, b, c]) {
      await _tap(tester, _attendee(id));
    }
    await _tap(tester, _payer(a));
    expect(await _canSave(tester), isTrue);
    expect(_key('meal-payer-amount-$a'), findsNothing);
    await _tap(tester, find.text('新增付款人'));
    await _tap(tester, _payer(b));
    await _tap(tester, _key('meal-confirm-payers'));
    expect(await _canSave(tester), isFalse);
    await _cashAmount(tester, 'payer', a, '600.25');
    await _show(tester, find.text('尚有付款金額未填妥。'));
    expect(find.text('金額剛好，無須找零'), findsNothing);
    expect(await _canSave(tester), isFalse);
    await _cashAmount(tester, 'payer', a, '300');
    for (final value in ['0', '-1', '300.001']) {
      await _cashAmount(tester, 'payer', b, value);
      expect(
        tester
            .widget<TextField>(
              find.descendant(
                of: _key('meal-payer-amount-$b'),
                matching: find.byType(TextField),
              ),
            )
            .decoration!
            .errorText,
        isNotNull,
      );
      expect(await _canSave(tester), isFalse);
    }
    await _cashAmount(tester, 'payer', b, '292.25');
    await _show(tester, find.text(r'還差 NT$8'));
    expect(await _canSave(tester), isFalse);
    await _cashAmount(tester, 'payer', b, '300.25');
    await _show(tester, find.text('金額剛好，無須找零'));
    expect(find.text('誰拿了找零？'), findsNothing);
    await _tap(tester, _key('meal-save'));
    final meal = (await repo.load()).quickMeals.single;
    expect(meal.total, 60025);
    expect(meal.payments, {a: 30000, b: 30025});
    expect(meal.changeReceived, isEmpty);
    expect(meal.people.keys, unorderedEquals([a, b, c]));
  });

  testWidgets('更換付款人保留交付金額，改為剛好付清後再超付要重選找零', (tester) async {
    final repo = MemorySplitRepository();
    const me = quickMealSelfId;
    final lin = await repo.createFriend('小林');
    final ming = await repo.createFriend('阿明');
    await _launch(tester, repo);
    await _amount(tester, '1200');
    await _tap(tester, _attendee(me));
    await _tap(tester, _payer(me));
    final add = _key('meal-add-payer');
    expect(tester.widget<TextButton>(add).onPressed, isNull);
    await _tap(tester, _attendee(lin));
    await _tap(tester, _attendee(ming));
    expect(tester.widget<TextButton>(add).onPressed, isNotNull);
    expect(find.text(r'先付全額 NT$1,200'), findsOneWidget);
    expect(_payer(lin), findsNothing);
    await _tap(tester, _key('meal-replace-payer-$me'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_payer(me), findsOneWidget);
    await _tap(tester, _key('meal-replace-payer-$me'));
    await _tap(tester, _key('meal-replacement-$lin'));
    expect(_payer(me), findsNothing);
    expect(_payer(lin), findsOneWidget);
    expect(_key('meal-payer-amount-$lin'), findsNothing);
    await _tap(tester, find.text('新增付款人'));
    await _tap(tester, _payer(ming));
    await _tap(tester, _key('meal-confirm-payers'));
    await _cashAmount(tester, 'payer', lin, '500');
    await _cashAmount(tester, 'payer', ming, '710');
    await _show(tester, find.text(r'找零 NT$10'));
    expect(find.text(r'帳單總額 NT$1,200'), findsOneWidget);
    expect(find.text(r'交給店家合計 NT$1,210'), findsOneWidget);
    await _tap(tester, _key('meal-change-$lin'));
    await _tap(tester, _key('meal-replace-payer-$lin'));
    expect(_key('meal-replacement-$ming'), findsNothing);
    await _tap(tester, _key('meal-replacement-$me'));
    await _show(tester, find.text(r'小林拿到 NT$10'));
    expect(await _canSave(tester), isTrue);
    await _cashAmount(tester, 'payer', ming, '700');
    await _show(tester, find.text('金額剛好，無須找零'));
    expect(find.text('誰拿了找零？'), findsNothing);
    expect(await _canSave(tester), isTrue);
    await _cashAmount(tester, 'payer', ming, '710');
    await _show(tester, _key('meal-change-$lin'));
    expect(
      tester.widget<CheckboxListTile>(_key('meal-change-$lin')).value,
      isFalse,
    );
    expect(await _canSave(tester), isFalse);
    await _tap(tester, _key('meal-change-$me'));
    await _tap(tester, _key('meal-save'));
    final meal = (await repo.load()).quickMeals.single;
    expect(meal.payments, {me: 50000, ming: 71000});
    expect(meal.changeReceived, {me: 1000});
  });

  testWidgets('找零可分拿或全給未付款者；調整出席同步清除找零，超分與少分均不可儲存', (tester) async {
    final repo = MemorySplitRepository();
    const a = quickMealSelfId;
    final b = await repo.createFriend('B');
    final c = await repo.createFriend('C');
    final d = await repo.createFriend('D');
    await _launch(tester, repo);
    await _amount(tester, '2196');
    for (final id in [a, b, c, d]) {
      await _tap(tester, _attendee(id));
    }
    await _tap(tester, _payer(a));
    await _tap(tester, find.text('新增付款人'));
    await _tap(tester, _payer(b));
    await _tap(tester, _key('meal-confirm-payers'));
    await _cashAmount(tester, 'payer', a, '600');
    await _cashAmount(tester, 'payer', b, '1600');
    await _show(tester, find.text(r'找零 NT$4'));
    expect(await _canSave(tester), isFalse);
    await _tap(tester, _key('meal-change-$b'));
    await _show(tester, find.text(r'已分配找零 NT$4。'));
    expect(await _canSave(tester), isTrue);
    await _tap(tester, _key('meal-change-$c'));
    await _cashAmount(tester, 'change', b, '2');
    await _cashAmount(tester, 'change', c, '1');
    await _show(tester, find.text(r'還有 NT$1 找零要分配。'));
    expect(await _canSave(tester), isFalse);
    await _cashAmount(tester, 'change', c, '3');
    await _show(tester, find.text(r'找零多分了 NT$1。'));
    expect(await _canSave(tester), isFalse);
    await _cashAmount(tester, 'change', c, '2');
    expect(await _canSave(tester), isTrue);

    await _tap(tester, _attendee(c));
    expect(find.textContaining(r'改為 NT$4'), findsOneWidget);
    await _tap(tester, find.text('確認移除'));
    await _show(tester, find.text(r'已分配找零 NT$4。'));
    expect(_key('meal-change-$c'), findsNothing);
    expect(_key('meal-change-amount-$b'), findsNothing);
    await _tap(tester, _attendee(c));
    await _tap(tester, _key('meal-change-$b'));
    expect(await _canSave(tester), isFalse);
    await _tap(tester, _key('meal-change-$c'));
    await _tap(tester, _key('meal-save'));
    final meal = (await repo.load()).quickMeals.single;
    expect(meal.payments, {a: 60000, b: 160000});
    expect(meal.changeReceived, {c: 400});
    expect(meal.shares.values, everyElement(54900));
    expect(
      meal.transfers
          .where((t) => t.fromId == c)
          .fold<int>(0, (n, t) => n + t.amount),
      55300,
    );
  });

  testWidgets('多人改回單人即清除舊交付和找零，重新切換多人要重新填寫', (tester) async {
    final repo = MemorySplitRepository();
    const a = quickMealSelfId;
    final b = await repo.createFriend('阿哲');
    final c = await repo.createFriend('小田');
    await _launch(tester, repo, size: const Size(320, 700), scale: 1.6);
    await _amount(tester, '90');
    for (final id in [a, b, c]) {
      await _tap(tester, _attendee(id));
    }
    await _tap(tester, _payer(a));
    await _tap(tester, find.text('新增付款人'));
    await _tap(tester, _payer(b));
    await _tap(tester, _key('meal-confirm-payers'));
    await _cashAmount(tester, 'payer', a, '40');
    await _cashAmount(tester, 'payer', b, '60');
    await _tap(tester, _key('meal-change-$c'));
    expect(await _canSave(tester), isTrue);
    await _tap(tester, _payer(b));
    expect(await _canSave(tester), isTrue);
    await _tap(tester, find.text('新增付款人'));
    await _tap(tester, _payer(b));
    await _tap(tester, _key('meal-confirm-payers'));
    expect(await _canSave(tester), isFalse);
    await _cashAmount(tester, 'payer', b, '60');
    expect(await _canSave(tester), isFalse);
    await _cashAmount(tester, 'payer', a, '40');
    expect(await _canSave(tester), isFalse);
    await _tap(tester, _key('meal-change-$b'));
    await _tap(tester, _attendee(b));
    await _tap(tester, find.text('確認移除'));
    await _tap(tester, _key('meal-save'));
    final meal = (await repo.load()).quickMeals.single;
    expect(meal.payments, {a: 9000});
    expect(meal.changeReceived, isEmpty);
    expect(meal.people.keys, unorderedEquals([a, c]));
    expect(tester.takeException(), isNull);
  });

  testWidgets('四人聚餐可複製及分享，回看同一餐，下一餐從空白開始', (tester) async {
    final repo = MemorySplitRepository();
    final lin = await repo.createFriend('小林');
    final an = await repo.createFriend('小安');
    final qing = await repo.createFriend('小晴');
    const account = '000123456789';
    await repo.setFriendAccount(lin, '822', account);
    final (:sent, :copied) = _captureLists(tester);
    await _launch(tester, repo);
    for (final id in [quickMealSelfId, lin, an, qing]) {
      await _tap(tester, _attendee(id));
    }
    await _tap(tester, _payer(lin));
    await _amount(tester, '1200');
    await _tap(tester, _key('meal-preview'));
    for (final id in [quickMealSelfId, lin, an, qing]) {
      final row = _key('meal-share-$id');
      await _show(tester, row);
      expect(
        find.descendant(of: row, matching: find.textContaining(r'NT$300')),
        findsOneWidget,
      );
    }
    for (final id in [quickMealSelfId, an, qing]) {
      final row = find.byKey(ValueKey((id, lin)));
      await _show(tester, row);
      expect(
        find.descendant(of: row, matching: find.textContaining(r'NT$300')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.textContaining('小林')),
        findsOneWidget,
      );
    }
    expect(find.byKey(ValueKey((lin, lin))), findsNothing);
    await _tap(tester, _key('meal-save'));
    expect(find.text('聚餐分帳結果'), findsOneWidget);
    final first = (await repo.load()).quickMeals.single;
    expect(first.shares.values, everyElement(30000));
    expect(first.shares, hasLength(4));
    expect(
      first.transfers.map((t) => t.fromId),
      unorderedEquals([quickMealSelfId, an, qing]),
    );
    expect(
      first.transfers.every((t) => t.toId == lin && t.amount == 30000),
      isTrue,
    );
    expect(sent, isEmpty);
    expect(copied, isEmpty);
    await _tap(tester, find.text('複製簡版清單'));
    expect(sent, isEmpty);
    await _tap(tester, find.text('分享分帳清單'));
    await _tap(tester, find.text('開啟系統分享'));
    expect(sent.single, copied.single);
    expect(sent.single, first.shareText);
    for (final name in ['小林', '小安', '小晴', '我']) {
      expect(sent.single, contains(name));
    }
    expect(sent.single, isNot(contains(account)));
    expect(sent.single, isNot(contains('6789')));
    expect(sent.single, isNot(contains('822')));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await _launch(tester, repo);
    for (final id in [quickMealSelfId, lin, an, qing]) {
      expect(tester.widget<FilterChip>(_attendee(id)).selected, isFalse);
    }
    expect(
      tester.widget<TextField>(_key('meal-amount')).controller!.text,
      isEmpty,
    );
    await _tap(tester, find.text('聚餐紀錄'));
    await _tap(tester, _key('meal-history-${first.id}'));
    expect(find.text('聚餐分帳結果'), findsOneWidget);
    await _tap(tester, find.byType(BackButton));
    await _tap(tester, find.byType(BackButton));

    for (final id in [an, qing]) {
      await _tap(tester, _attendee(id));
    }
    await _tap(tester, _payer(qing));
    await _amount(tester, '180');
    await _tap(tester, _key('meal-save'));
    final after = await repo.load();
    expect(after.quickMeals, hasLength(2));
    final second = after.quickMeals.firstWhere((meal) => meal.id != first.id);
    expect(second.shares, {an: 9000, qing: 9000});
    expect(second.transfers.single.fromId, an);
    expect(second.transfers.single.toId, qing);
    expect(second.transfers.single.amount, 9000);
    expect(after.groups, isEmpty);
  });

  testWidgets('從歷史紀錄複製與分享同一份清單，保留餐期及尾差，沒有收款資料或重複儲存', (tester) async {
    final repo = _CountingMealRepository();
    final lin = await repo.createFriend('小林');
    final qing = await repo.createFriend('小晴');
    await repo.setFriendAccount(lin, '822', '000123456789');
    final meal = QuickMeal.recorded(
      id: '過去的一餐',
      createdAt: DateTime(2024, 3, 17, 12),
      total: 100000,
      payerId: lin,
      people: {quickMealSelfId: '小安', lin: '小林', qing: '小晴'},
      shares: {quickMealSelfId: 33334, lin: 33333, qing: 33333},
    );
    await repo.saveQuickMeal(meal);
    final (:sent, :copied) = _captureLists(tester);
    await _launch(tester, repo, openForm: false);
    await _tap(tester, find.text('全部聚餐紀錄'));
    final historyRow = _key('meal-history-${meal.id}');
    expect(
      find.descendant(of: historyRow, matching: find.textContaining('已儲存')),
      findsOneWidget,
    );
    await _tap(tester, historyRow);
    expect(find.text('已儲存'), findsOneWidget);
    expect(find.textContaining('已付款'), findsNothing);
    expect(sent, isEmpty);
    expect(copied, isEmpty);
    await _tap(tester, find.text('複製簡版清單'));
    await _tap(tester, find.text('分享分帳清單'));
    await _tap(tester, find.text('開啟系統分享'));
    const expected = r'''2024/03/17 聚餐分帳
總額 NT$1,000｜3 人平分
付款人：小林

小安 → 小林　NT$333.34
小晴 → 小林　NT$333.33''';
    expect(copied.single, expected);
    expect(sent.single, copied.single);
    expect(repo.saveCalls, 1);
    expect((await repo.load()).quickMeals.single.id, meal.id);
  });

  testWidgets('窄螢幕與大字級可分別勾選同名朋友，三人平分的尾差與勾選順序無關', (tester) async {
    final repo = MemorySplitRepository();
    final lin1 = await repo.createFriend('小林');
    final lin2 = await repo.createFriend('小林');
    final people = (await repo.load()).quickMealPeople;
    expect(people[lin1], isNot(people[lin2]));
    await _launch(tester, repo, size: const Size(320, 640), scale: 1.6);
    for (final id in [lin2, lin1, quickMealSelfId]) {
      await _tap(tester, _attendee(id));
    }
    await _tap(tester, _payer(lin2));
    await _amount(tester, '1000');
    await _tap(tester, _key('meal-preview'));
    final orderedIds = [quickMealSelfId, lin1, lin2]..sort();
    for (final id in orderedIds) {
      final row = _key('meal-share-$id');
      await _show(tester, row);
      final expected = id == orderedIds.first ? r'NT$333.34' : r'NT$333.33';
      expect(
        find.descendant(of: row, matching: find.text(expected)),
        findsOneWidget,
      );
    }
    await _tap(tester, _attendee(lin1));
    await _tap(tester, _attendee(lin1));
    await _tap(tester, _key('meal-save'));
    final meal = (await repo.load()).quickMeals.single;
    expect(meal.payerId, lin2);
    expect(meal.shares, {
      for (final id in orderedIds) id: id == orderedIds.first ? 33334 : 33333,
    });
    expect(meal.shares.values.fold<int>(0, (n, share) => n + share), 100000);
    expect(tester.takeException(), isNull);
  });

  testWidgets('失敗後保留輸入可重試，連點同一個儲存動作只留下單筆', (tester) async {
    final repo = _RetryRepository();
    final friend = await repo.createFriend('小林');
    await _launch(tester, repo);
    await _tap(tester, _attendee(quickMealSelfId));
    await _tap(tester, _attendee(friend));
    await _tap(tester, _payer(friend));
    await _amount(tester, '701.25');
    await _tap(tester, find.text('新增付款人'));
    await _tap(tester, _payer(quickMealSelfId));
    await _tap(tester, _key('meal-confirm-payers'));
    await _cashAmount(tester, 'payer', friend, '600');
    await _cashAmount(tester, 'payer', quickMealSelfId, '105.25');
    await _tap(tester, _key('meal-change-$friend'));
    final save = _key('meal-save');
    await _tap(tester, save);
    expect(find.text('再試一次'), findsOneWidget);
    expect(find.textContaining('這餐尚未儲存，輸入已保留'), findsOneWidget);
    expect(find.textContaining('空間'), findsNothing);
    expect(find.text('聚餐分帳結果'), findsNothing);
    expect(find.text('已儲存'), findsNothing);
    expect((await repo.load()).quickMeals, isEmpty);
    await _show(tester, _key('meal-amount'));
    expect(
      tester.widget<TextField>(_key('meal-amount')).controller!.text,
      '701.25',
    );
    await _show(tester, _payer(friend));
    expect(tester.widget<CheckboxListTile>(_payer(friend)).value, isTrue);
    for (final id in [quickMealSelfId, friend]) {
      await _show(tester, _attendee(id));
      expect(tester.widget<FilterChip>(_attendee(id)).selected, isTrue);
    }
    await _show(tester, save);
    await tester.tap(save);
    await tester.tap(save);
    await tester.pump();
    expect(find.text('儲存中…'), findsOneWidget);
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    expect((await repo.load()).quickMeals, isEmpty);
    expect(repo.attempts, hasLength(2));
    expect(repo.attempts.toSet(), hasLength(1));
    repo.resume.complete();
    await tester.pumpAndSettle();
    final saved = (await repo.load()).quickMeals.single;
    expect(saved.total, 70125);
    expect(saved.payments, {friend: 60000, quickMealSelfId: 10525});
    expect(saved.changeReceived, {friend: 400});
    expect(find.text('聚餐分帳結果'), findsOneWidget);
    expect(find.text('已儲存'), findsOneWidget);
  });
}

class _CountingMealRepository extends MemorySplitRepository {
  int saveCalls = 0;

  @override
  Future<void> saveQuickMeal(QuickMeal meal) async {
    saveCalls++;
    await super.saveQuickMeal(meal);
  }
}

class _RetryRepository extends MemorySplitRepository {
  final attempts = <String>[];
  final resume = Completer<void>();

  @override
  Future<void> saveQuickMeal(QuickMeal meal) async {
    attempts.add(meal.id);
    if (attempts.length == 1) throw const FormatException('暫時無法寫入');
    await resume.future;
    await super.saveQuickMeal(meal);
  }
}
