import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:split_together/app.dart';
import 'package:split_together/data/memory_repository.dart';
import 'package:split_together/domain.dart';

Finder key(String value) => find.byKey(ValueKey(value));

void main() {
  test('台幣金額先驗證整筆格式，保留整數分、上限與零值規則', () {
    for (final value in ['2196', '2,196', r'NT$2,196', r' NT$ 2,196.00 ']) {
      expect(Money.parseTwd(value), 219600, reason: value);
    }
    expect(Money.parseTwd('2,196.50'), 219650);
    expect(Money.parseTwd(r'NT$99,999,999.99'), Money.maxMinor);
    expect(Money.parseTwd('0', allowZero: true), 0);
    for (final value in [
      '',
      '0',
      '21,96',
      '2,,196',
      '1,200,00',
      '1234,567',
      ',196',
      '2,196,',
      '2,196.123',
      '100,000,000',
      r'US$2,196',
      'USD 2196',
      '￥2196',
      '帳單 2196 元',
      '2196 300',
      '21\n96',
      '-1',
      '+1',
      '2e3',
    ]) {
      expect(() => Money.parseTwd(value), throwsFormatException, reason: value);
    }
  });

  testWidgets('窄螢幕貼上原文、下一個跳過更換按鈕、完成收鍵盤顯示找零，手動儲存保留精度', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 540);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetViewInsets);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final repo = MemorySplitRepository();
    await repo.setAppearance(AppAppearance.dark);
    const name = '小林的名字很長需要完整顯示與報讀';
    final friend = await repo.createFriend(name);
    final other = await repo.createFriend('小美');
    const me = quickMealSelfId;
    var clipboard = '21\n96';
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async =>
          call.method == 'Clipboard.getData' ? {'text': clipboard} : null,
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(SplitTogetherApp(repository: repo));
    await tester.pumpAndSettle();
    Future<void> show(Finder target) async {
      if (target.evaluate().isEmpty) {
        final scroll = find
            .descendant(
              of: find.byType(ListView).first,
              matching: find.byType(Scrollable),
            )
            .first;
        tester.state<ScrollableState>(scroll).position.jumpTo(0);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(target, 125, scrollable: scroll);
      }
      await Scrollable.ensureVisible(tester.element(target), alignment: .5);
      await tester.pumpAndSettle();
    }

    Future<void> tap(Finder target) async {
      await show(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    Finder edit(Finder target) =>
        find.descendant(of: target, matching: find.byType(EditableText));
    EditableText field(Finder target) =>
        tester.widget<EditableText>(edit(target));
    Future<void> enter(Finder target, String value) async {
      await show(target);
      await tester.enterText(target, value);
      await tester.pumpAndSettle();
    }

    Future<void> paste(Finder target, String value) async {
      await enter(target, '');
      clipboard = value;
      await tester
          .state<EditableTextState>(edit(target))
          .pasteText(SelectionChangedCause.toolbar);
      await tester.pumpAndSettle();
      expect(field(target).controller.text, value);
    }

    await tap(find.text('開始聚餐分帳'));
    final bill = key('meal-amount');
    await paste(bill, '21\n96');
    expect(find.textContaining('請輸入一筆台幣金額'), findsOneWidget);
    await paste(bill, r'NT$99,999,999.99');
    for (final id in [me, friend, other]) {
      await tap(key('meal-attendee-$id'));
    }
    Future<void> checkPerson(Finder tile) async {
      await show(tile);
      expect(
        find.descendant(of: tile, matching: find.text('林')),
        findsOneWidget,
      );
      final fullName = find.descendant(of: tile, matching: find.text(name));
      expect(tester.getSize(fullName).height, greaterThan(40));
      expect(tester.getSize(tile).height, greaterThanOrEqualTo(48));
    }

    await checkPerson(key('meal-attendee-$friend'));
    // 勾選順序與畫面順序相反，下一欄應跟著畫面走。
    await tap(key('meal-payer-$friend'));
    await checkPerson(key('meal-payer-$friend'));
    expect(find.text(r'先付全額 NT$99,999,999.99'), findsOneWidget);
    await paste(bill, r'NT$2,196');
    await tap(key('meal-add-payer'));
    await tap(key('meal-payer-$me'));
    await tap(key('meal-confirm-payers'));
    final first = key('meal-payer-amount-$me');
    final second = key('meal-payer-amount-$friend');
    await paste(first, '21,96');
    expect(find.textContaining('請輸入一筆台幣金額'), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    expect(field(first).focusNode.hasFocus, isTrue);
    await enter(first, '600');
    expect(find.textContaining('還差 '), findsNothing);
    expect(find.textContaining('交給店家合計'), findsNothing);
    expect(find.text('誰拿了找零？'), findsNothing);
    tester.view.viewInsets = const FakeViewPadding(bottom: 190);
    await tester.pumpAndSettle();
    expect(field(first).textInputAction, TextInputAction.next);
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    expect(field(second).focusNode.hasFocus, isTrue);
    expect(field(first).controller.text, '600');
    expect(field(second).textInputAction, TextInputAction.done);
    await paste(second, r'NT$1,600');
    expect(find.bySemanticsLabel(RegExp('$name交給店家多少')), findsOneWidget);
    expect(
      find.descendant(of: key('meal-payer-$friend'), matching: find.text('先付')),
      findsOneWidget,
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    expect(find.text(r'找零 NT$4').hitTestable(), findsOneWidget);
    expect((await repo.load()).quickMeals, isEmpty);
    await tap(key('meal-change-$other'));
    await tap(key('meal-change-$friend'));
    await checkPerson(key('meal-change-$friend'));
    expect(
      find.descendant(
        of: key('meal-change-$friend'),
        matching: find.text('拿找零'),
      ),
      findsOneWidget,
    );
    await paste(key('meal-change-amount-$other'), '2 元和 3 元');
    expect(find.textContaining('請輸入一筆台幣金額'), findsOneWidget);
    await show(key('meal-save'));
    expect(tester.widget<FilledButton>(key('meal-save')).onPressed, isNull);
    await paste(key('meal-change-amount-$other'), r'NT$2.50');
    await enter(key('meal-change-amount-$friend'), '1.5');
    await tap(key('meal-save'));
    final meal = (await repo.load()).quickMeals.single;
    expect(meal.total, 219600);
    expect(meal.payments, {me: 60000, friend: 160000});
    expect(meal.changeReceived, {other: 250, friend: 150});
    expect(tester.takeException(), isNull);
  });
}
