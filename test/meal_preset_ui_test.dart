import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:split_together/app.dart';
import 'package:split_together/data/memory_repository.dart';
import 'package:split_together/domain.dart';

Finder _key(String key) => find.byKey(ValueKey(key));
Finder _member(String id) => _key('preset-member-$id');
Finder _attendee(String id) => _key('meal-attendee-$id');

Future<void> _show(WidgetTester t, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    final list = find
        .descendant(
          of: find.byType(ListView).first,
          matching: find.byType(Scrollable),
        )
        .first;
    t.state<ScrollableState>(list).position.jumpTo(0);
    await t.pumpAndSettle();
    await t.scrollUntilVisible(finder, 180, scrollable: list);
  }
  await t.ensureVisible(finder);
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, Finder finder) async {
  await _show(t, finder);
  await t.tap(finder);
  await t.pumpAndSettle();
}

Future<void> _launch(
  WidgetTester t,
  MemorySplitRepository repo, {
  bool narrow = false,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = narrow ? const Size(320, 540) : const Size(430, 1100);
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  if (narrow) {
    t.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await repo.setAppearance(AppAppearance.dark);
  }
  await t.pumpWidget(SplitTogetherApp(repository: repo));
  await t.pumpAndSettle();
  await _tap(t, find.text('開始聚餐分帳'));
}

void main() {
  const me = quickMealSelfId;
  testWidgets('本人提醒按 ID 判斷，加入自己不改付款人，未參與仍可代算', (t) async {
    final repo = MemorySplitRepository();
    await repo.setDefaultName('小林');
    final lin = await repo.createFriend('小林');
    final an = await repo.createFriend('小安');
    await _launch(t, repo);
    final join = find.text('把我也加進去');
    expect(join, findsNothing);
    await t.enterText(_key('meal-amount'), '600');
    await _tap(t, _attendee(lin));
    expect(join, findsOneWidget);
    await _tap(t, _attendee(an));
    await _tap(t, _key('meal-payer-$lin'));
    await _tap(t, join);
    expect(join, findsNothing);
    expect(find.text('已選 3 人'), findsOneWidget);
    await _tap(t, _attendee(me));
    expect(join, findsOneWidget);
    await _tap(t, _key('meal-save'));
    expect(find.text('你未參與這餐'), findsOneWidget);
    final meal = (await repo.load()).quickMeals.single;
    expect(meal.people.keys, unorderedEquals([lin, an]));
    expect(meal.payments, {lin: 60000});
  });

  testWidgets('從已選出席者存組合，排除臨時朋友，增改刪組合不會改草稿', (t) async {
    final repo = MemorySplitRepository();
    final first = await repo.createFriend('小林');
    final second = await repo.createFriend('小林');
    await _launch(t, repo);
    await _tap(t, _attendee(me));
    await _tap(t, _attendee(first));
    await _tap(t, _key('meal-add-guest'));
    await t.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '臨時阿明',
    );
    await _tap(t, find.widgetWithText(FilledButton, '儲存'));
    await _tap(t, find.text('常用組合'));
    await _tap(t, find.text('新增組合'));
    expect(t.widget<CheckboxListTile>(_member(me)).value, isTrue);
    expect(t.widget<CheckboxListTile>(_member(first)).value, isTrue);
    expect(t.widget<CheckboxListTile>(_member(second)).value, isFalse);
    expect(find.text('臨時阿明'), findsNothing);
    final save = find.widgetWithText(FilledButton, '儲存組合');
    expect(t.widget<FilledButton>(save).onPressed, isNull);
    await t.enterText(find.byType(TextField), '  宵夜  ');
    await _tap(t, save);
    final preset = (await repo.load()).mealPresets.single;
    expect(preset.memberIds, unorderedEquals([me, first]));
    expect(preset.name, '宵夜');
    await _tap(t, find.byTooltip('宵夜的組合選項'));
    await _tap(t, find.text('編輯組合'));
    await _tap(t, _member(first));
    expect(t.widget<FilledButton>(save).onPressed, isNull);
    await _tap(t, _member(second));
    await t.enterText(find.byType(TextField), '早餐');
    await _tap(t, save);
    final changed = (await repo.load()).mealPresets.single;
    expect(changed.id, preset.id);
    expect(changed.memberIds, unorderedEquals([me, second]));
    for (final confirm in [false, true]) {
      await _tap(t, find.byTooltip('早餐的組合選項'));
      await _tap(t, find.text('刪除組合'));
      await _tap(t, find.text(confirm ? '刪除組合' : '取消'));
      expect((await repo.load()).mealPresets, hasLength(confirm ? 0 : 1));
    }
    await _tap(t, find.byType(BackButton));
    expect(find.text('已選 3 人'), findsOneWidget);
    expect(t.widget<FilterChip>(_attendee(first)).selected, isTrue);
    expect(t.widget<FilterChip>(_attendee(second)).selected, isFalse);
    expect((await repo.load()).quickMeals, isEmpty);
  });

  testWidgets('套用組合只補出席，不覆蓋已選者、付款及找零，略過已移出的同名者', (t) async {
    final repo = MemorySplitRepository();
    final a = await repo.createFriend('小林');
    final b = await repo.createFriend('阿明');
    final c = await repo.createFriend('小安');
    final removed = await repo.createFriend('小林');
    await repo.saveMealPreset(name: '晚餐', memberIds: [a, me, removed]);
    await repo.archiveFriend(removed);
    await _launch(t, repo);
    expect(find.text('已選 0 人'), findsOneWidget);
    await t.enterText(_key('meal-amount'), '2196');
    for (final id in [a, b, c]) {
      await _tap(t, _attendee(id));
    }
    await _tap(t, _key('meal-payer-$a'));
    await _tap(t, find.text('新增付款人'));
    await _tap(t, _key('meal-payer-$b'));
    await _tap(t, _key('meal-confirm-payers'));
    for (final payment in {a: '600', b: '1600'}.entries) {
      final input = _key('meal-payer-amount-${payment.key}');
      await _show(t, input);
      await t.enterText(input, payment.value);
      await t.pumpAndSettle();
    }
    await _tap(t, _key('meal-change-$c'));
    await _tap(t, find.text('常用組合'));
    expect(find.textContaining('略過 1 位'), findsOneWidget);
    await _tap(t, find.text('晚餐'));
    expect(find.text('已選 4 人'), findsOneWidget);
    expect(find.textContaining('已新增 1 位出席者。略過 1 位'), findsOneWidget);
    await _tap(t, _key('meal-save'));
    final meal = (await repo.load()).quickMeals.single;
    expect(meal.people.keys, unorderedEquals([a, b, c, me]));
    expect(meal.payments, {a: 60000, b: 160000});
    expect(meal.changeReceived, {c: 400});
    expect(meal.selfShare, 54900);
  });

  testWidgets('窄版深色大字可從空白新增與帶入，無效組合需先編輯，沒有預設付款人', (t) async {
    final repo = MemorySplitRepository();
    final a = await repo.createFriend('小林和他的超級長名字');
    final b = await repo.createFriend('小安');
    final old = await repo.createFriend('小陳');
    await repo.saveMealPreset(name: '舊組合', memberIds: [me, old]);
    await repo.archiveFriend(old);
    await _launch(t, repo, narrow: true);
    await _tap(t, find.text('常用組合'));
    await _tap(t, find.text('舊組合'));
    expect(find.textContaining('請先編輯組合'), findsOneWidget);
    await _tap(t, find.text('新增組合'));
    await t.enterText(find.byType(TextField), '週末早午餐');
    await _tap(t, _member(a));
    await _tap(t, _member(b));
    await _tap(t, find.text('儲存組合'));
    await _tap(t, find.text('週末早午餐'));
    await _show(t, find.text('已選 2 人'));
    await _tap(t, find.text('把我也加進去'));
    expect(find.text('已選 3 人'), findsOneWidget);
    await _show(t, _key('meal-payer-$a'));
    expect(t.widget<CheckboxListTile>(_key('meal-payer-$a')).value, isFalse);
    await _show(t, _key('meal-amount'));
    expect(t.widget<TextField>(_key('meal-amount')).controller!.text, isEmpty);
    expect((await repo.load()).quickMeals, isEmpty);
    expect(t.takeException(), isNull);
  });
}
