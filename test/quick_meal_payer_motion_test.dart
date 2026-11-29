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

Future<({String lin, String chen})> _openMeal(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(480, 1600);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final repo = MemorySplitRepository();
  final lin = await repo.createFriend('小林');
  final chen = await repo.createFriend('小陳');
  await tester.pumpWidget(SplitTogetherApp(repository: repo));
  await tester.pumpAndSettle();
  await tester.tap(find.text('開始聚餐分帳'));
  await tester.pumpAndSettle();
  await tester.enterText(_key('meal-amount'), '2196');
  for (final id in [quickMealSelfId, lin, chen]) {
    await tester.tap(_key('meal-attendee-$id'));
    await tester.pumpAndSettle();
  }
  await tester.tap(_payer(quickMealSelfId));
  await tester.pumpAndSettle();
  return (lin: lin, chen: chen);
}

void main() {
  testWidgets('第二位付款人勾選及取消後，兩個金額欄會在 180 ms 內展開及收合', (tester) async {
    final people = await _openMeal(tester);
    final rows = [quickMealSelfId, people.lin, people.chen]
      ..sort(
        (a, b) => tester
            .getTopLeft(_payer(a))
            .dy
            .compareTo(tester.getTopLeft(_payer(b)).dy),
      );
    expect(rows.first, quickMealSelfId);
    final payers = rows.take(2).toList();
    double gap(int row) =>
        tester.getTopLeft(_payer(rows[row + 1])).dy -
        tester.getTopLeft(_payer(rows[row])).dy;
    final single = [gap(0), gap(1)];
    for (final id in payers) {
      expect(_amount(id), findsNothing);
    }
    expect(_canSave(tester), isTrue);
    await tester.tap(_payer(payers.last));
    await tester.pump();
    expect(_canSave(tester), isFalse);

    await tester.pump(const Duration(milliseconds: 90));
    final opening = [gap(0), gap(1)];
    await tester.pump(const Duration(milliseconds: 90));
    final expanded = [gap(0), gap(1)];
    await tester.pump(const Duration(milliseconds: 90));
    for (var i = 0; i < payers.length; i++) {
      expect(opening[i], greaterThan(single[i]));
      expect(opening[i], lessThan(expanded[i]));
      expect(gap(i), expanded[i]);
    }

    await tester.tap(_payer(payers.last));
    await tester.pump();
    expect(_canSave(tester), isTrue);
    await tester.pump(const Duration(milliseconds: 90));
    for (var i = 0; i < payers.length; i++) {
      expect(gap(i), greaterThan(single[i]));
      expect(gap(i), lessThan(expanded[i]));
    }
    await tester.pump(const Duration(milliseconds: 90));
    for (var i = 0; i < payers.length; i++) {
      expect(gap(i), single[i]);
      expect(_amount(payers[i]).hitTestable(), findsNothing);
    }
    await tester.pumpAndSettle();
    for (final id in payers) {
      expect(_amount(id), findsNothing);
    }
  });

  testWidgets('切換第三位付款人會保留輸入框的文字、焦點、選取範圍和游標', (tester) async {
    final people = await _openMeal(tester);
    const self = quickMealSelfId;
    await tester.tap(_payer(people.lin));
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
    await tester.tap(_payer(people.chen));
    await tester.pump();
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
    await tester.tap(_payer(people.lin));
    await tester.pumpAndSettle();
    expect(_editable(tester, self).controller.text, isEmpty);
    expect(_editable(tester, people.lin).controller.text, isEmpty);
    expect(_canSave(tester), isFalse);
  });

  testWidgets('減少動態效果開啟時，付款欄直接切換至最終高度', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final people = await _openMeal(tester);
    double rowGap() =>
        (tester.getTopLeft(_payer(people.lin)) -
                tester.getTopLeft(_payer(quickMealSelfId)))
            .dy;
    final single = rowGap();
    await tester.tap(_payer(people.lin));
    await tester.pump();
    final expanded = rowGap();
    expect(expanded, greaterThan(single));
    await tester.pump(const Duration(milliseconds: 180));
    expect(rowGap(), expanded);
    await tester.tap(_payer(people.lin));
    await tester.pump();
    expect(rowGap(), single);
    expect(_amount(quickMealSelfId), findsNothing);
    expect(_amount(people.lin), findsNothing);
    expect(_canSave(tester), isTrue);
  });
}
