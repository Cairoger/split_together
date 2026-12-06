import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:split_together/app.dart';
import 'package:split_together/data/memory_repository.dart';
import 'package:split_together/domain.dart';

Finder _key(String value) => find.byKey(ValueKey(value));
Finder _payer(String id) => _key('meal-payer-$id');
Finder _amount(String id) => _key('meal-payer-amount-$id');

EditableText _editable(WidgetTester tester, String id) =>
    tester.widget<EditableText>(
      find.descendant(of: _amount(id), matching: find.byType(EditableText)),
    );

bool _canSave(WidgetTester tester) =>
    tester.widget<FilledButton>(_key('meal-save')).onPressed != null;

Future<({String lin, String chen})> _openMeal(
  WidgetTester tester, {
  bool four = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(480, four ? 2600 : 1600);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final repo = MemorySplitRepository();
  final lin = await repo.createFriend('小林');
  final chen = await repo.createFriend('小陳');
  final fourth = four ? await repo.createFriend('小安') : null;
  await tester.pumpWidget(SplitTogetherApp(repository: repo));
  await tester.pumpAndSettle();
  await tester.tap(find.text('開始聚餐分帳'));
  await tester.pumpAndSettle();
  await tester.enterText(_key('meal-amount'), '2196');
  for (final id in [quickMealSelfId, lin, chen, ?fourth]) {
    await tester.tap(_key('meal-attendee-$id'));
    await tester.pumpAndSettle();
  }
  await tester.tap(_payer(quickMealSelfId));
  await tester.pumpAndSettle();
  return (lin: lin, chen: chen);
}

Future<void> _addPayer(WidgetTester tester, String id) async {
  await tester.tap(find.text('新增付款人'));
  await tester.pump();
  await tester.tap(_payer(id));
  await tester.pump();
  await tester.tap(_key('meal-confirm-payers'));
  await tester.pump();
}

double _visibleHeight(WidgetTester tester, String id) {
  final field = _amount(id);
  if (field.evaluate().isEmpty) return 0;
  final clip = find.ancestor(of: field, matching: find.byType(SizeTransition));
  return tester.getSize(clip.first).height;
}

void main() {
  testWidgets('第二位付款人勾選及取消後，兩個金額欄會在 180 ms 內展開及收合', (tester) async {
    final people = await _openMeal(tester);
    final payers = [quickMealSelfId, people.lin];
    expect(_payer(people.lin), findsNothing);
    for (final id in payers) {
      expect(_amount(id), findsNothing);
    }
    expect(_canSave(tester), isTrue);
    await _addPayer(tester, people.lin);
    expect(_canSave(tester), isFalse);

    await tester.pump(const Duration(milliseconds: 90));
    final opening = {for (final id in payers) id: _visibleHeight(tester, id)};
    await tester.pump(const Duration(milliseconds: 90));
    final expanded = {for (final id in payers) id: _visibleHeight(tester, id)};
    await tester.pump(const Duration(milliseconds: 90));
    for (final id in payers) {
      expect(opening[id], greaterThan(0));
      expect(opening[id], lessThan(expanded[id]!));
      expect(_visibleHeight(tester, id), expanded[id]);
    }

    await tester.tap(_payer(people.lin));
    await tester.pump();
    expect(_canSave(tester), isTrue);
    await tester.pump(const Duration(milliseconds: 90));
    for (final id in payers) {
      expect(_visibleHeight(tester, id), greaterThan(0));
      expect(_visibleHeight(tester, id), lessThan(expanded[id]!));
      expect(_amount(id).hitTestable(), findsNothing);
      expect(_editable(tester, id).focusNode.canRequestFocus, isFalse);
      expect(find.bySemanticsLabel(RegExp('交給店家多少')), findsNothing);
    }
    await tester.pump(const Duration(milliseconds: 90));
    for (final id in payers) {
      expect(_visibleHeight(tester, id), 0);
    }
    await tester.pumpAndSettle();
    for (final id in payers) {
      expect(_amount(id), findsNothing);
    }
  });

  testWidgets('切換第三位付款人會保留輸入框的文字、焦點、選取範圍和游標', (tester) async {
    final people = await _openMeal(tester);
    const self = quickMealSelfId;
    await _addPayer(tester, people.lin);
    await tester.pumpAndSettle();
    await tester.enterText(_amount(people.lin), '1600');
    await tester.enterText(_amount(self), '600.25');
    await tester.pumpAndSettle();
    final controller = _editable(tester, self).controller;
    final focus = _editable(tester, self).focusNode;
    void expectInput(TextSelection selection) {
      final field = _editable(tester, self);
      expect(
        field.controller.value,
        TextEditingValue(text: '600.25', selection: selection),
      );
      expect(field.focusNode.hasFocus, isTrue);
      expect(field.focusNode, same(focus));
      expect(_editable(tester, people.lin).controller.text, '1600');
    }

    const selection = TextSelection(baseOffset: 1, extentOffset: 3);
    controller.selection = selection;
    await _addPayer(tester, people.chen);
    await tester.pump(const Duration(milliseconds: 60));
    expectInput(selection);

    const cursor = TextSelection.collapsed(offset: 2);
    controller.selection = cursor;
    await tester.tap(_payer(people.chen));
    await tester.pumpAndSettle();
    expectInput(cursor);
    final otherAttendee = _key('meal-attendee-${people.chen}');
    await tester.tap(otherAttendee);
    await tester.pumpAndSettle();
    expectInput(cursor);
    await tester.tap(otherAttendee);
    await tester.pumpAndSettle();
    expectInput(cursor);

    // 收合未結束前再次加入第二位，兩筆交付金額仍須重新填寫。
    await tester.tap(_payer(people.lin));
    await tester.pump();
    expect(_canSave(tester), isTrue);
    await tester.pump(const Duration(milliseconds: 60));
    await _addPayer(tester, people.lin);
    await tester.pumpAndSettle();
    expect(_editable(tester, self).controller.text, isEmpty);
    expect(_editable(tester, people.lin).controller.text, isEmpty);
    expect(_canSave(tester), isFalse);
  });

  testWidgets('找零淡出時立即退出觸控、焦點和報讀', (tester) async {
    const self = quickMealSelfId;
    final people = await _openMeal(tester, four: true);
    await _addPayer(tester, people.lin);
    await tester.pumpAndSettle();
    await tester.enterText(_amount(self), '600');
    await tester.enterText(_amount(people.lin), '1600');
    await tester.pumpAndSettle();
    final receiver = _key('meal-change-${people.chen}');
    await tester.tap(receiver);
    await tester.pumpAndSettle();
    await tester.tap(_key('meal-change-$self'));
    await tester.pumpAndSettle();
    final input = find.descendant(
      of: _key('meal-change-amount-${people.chen}'),
      matching: find.byType(EditableText),
    );
    final heading = find.bySemanticsLabel(RegExp('誰拿了找零'));
    expect(heading, findsOneWidget);
    expect(
      tester.widget<EditableText>(input).focusNode.canRequestFocus,
      isTrue,
    );
    // 暫時清空付款欄會保留找零草稿，能檢查離場中的輸入欄是否仍可取得焦點。
    await tester.enterText(_amount(people.lin), '');
    await tester.pump();
    expect(find.text('誰拿了找零？'), findsOneWidget);
    expect(receiver.hitTestable(), findsNothing);
    expect(heading, findsNothing);
    expect(
      tester.widget<EditableText>(input).focusNode.canRequestFocus,
      isFalse,
    );
    expect(_canSave(tester), isFalse);
    await tester.pumpAndSettle();
    expect(receiver, findsNothing);
  });

  for (final reduceMotion in [false, true]) {
    final flag = reduceMotion ? 'reduceMotion' : 'disableAnimations';
    testWidgets('$flag 單獨啟用時付款欄與找零立即切換，第三人拿找零仍正確結算', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(
            disableAnimations: !reduceMotion,
            reduceMotion: reduceMotion,
          );
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final people = await _openMeal(tester, four: true);
      const self = quickMealSelfId;
      final payers = [self, people.lin];
      await _addPayer(tester, people.lin);
      final context = tester.element(_amount(self));
      expect(MediaQuery.disableAnimationsOf(context), !reduceMotion);
      expect(MediaQuery.reduceMotionOf(context), reduceMotion);
      final heights = {
        for (final id in payers) id: tester.getSize(_amount(id)).height,
      };
      for (final id in payers) {
        expect(_amount(id).hitTestable(), findsOneWidget);
        expect(
          find.ancestor(of: _amount(id), matching: find.byType(SizeTransition)),
          findsNothing,
        );
      }
      await tester.pump(const Duration(milliseconds: 180));
      for (final id in payers) {
        expect(tester.getSize(_amount(id)).height, heights[id]);
      }
      await tester.tap(_payer(people.lin));
      await tester.pump();
      expect(_amount(self), findsNothing);
      expect(_amount(people.lin), findsNothing);
      expect(_canSave(tester), isTrue);
      await _addPayer(tester, people.lin);
      await tester.enterText(_amount(self), '600');
      await tester.enterText(_amount(people.lin), '1600');
      await tester.pump();
      final receiver = _key('meal-change-${people.chen}');
      expect(receiver.hitTestable(), findsOneWidget);
      for (final target in [find.text(r'找零 NT$4'), find.text('誰拿了找零？')]) {
        expect(target, findsOneWidget);
        final fades = find.ancestor(
          of: target,
          matching: find.byType(FadeTransition),
        );
        for (final fade in tester.widgetList<FadeTransition>(fades)) {
          expect(fade.opacity.value, 1);
        }
      }
      await tester.enterText(_amount(people.lin), '1596');
      await tester.pump();
      expect(receiver, findsNothing);
      await tester.enterText(_amount(people.lin), '1600');
      await tester.pump();
      await tester.tap(receiver);
      await tester.pump();
      expect(_canSave(tester), isTrue);
      await tester.tap(_key('meal-save'));
      await tester.pumpAndSettle();
      expect(find.text(r'這餐你應收 NT$51'), findsOneWidget);
      expect(find.text(r'你的餐費 NT$549'), findsOneWidget);
    });
  }
}
