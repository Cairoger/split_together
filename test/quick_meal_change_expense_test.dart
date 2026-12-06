import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:split_together/app.dart';
import 'package:split_together/data/memory_repository.dart';
import 'package:split_together/domain.dart';

Finder _key(String id) => find.byKey(ValueKey(id));

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _enter(WidgetTester tester, String field, String value) async {
  await tester.enterText(_key(field), value);
  await tester.pumpAndSettle();
}

String _input(WidgetTester tester, String field) => tester
    .widget<EditableText>(
      find.descendant(of: _key(field), matching: find.byType(EditableText)),
    )
    .controller
    .text;

void main() {
  for (final (label, mine, friend, other, receivable) in const [
    ('阿明拿全部找零', 0, 400, 0, 5100),
    ('我拿全部找零', 400, 0, 0, 4700),
    ('我與阿明各拿兩元', 200, 200, 0, 4900),
    ('未付款的小安拿全部找零', 0, 0, 400, 5100),
  ]) {
    testWidgets('四人平分，$label，明確記帳後只記入本人餐費 549 元', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(440, 1700);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final repo = MemorySplitRepository();
      const self = quickMealSelfId;
      final ming = await repo.createFriend('阿明');
      final an = await repo.createFriend('小安');
      final chen = await repo.createFriend('小陳');
      final change = {
        if (mine > 0) self: mine,
        if (friend > 0) ming: friend,
        if (other > 0) an: other,
      };
      await tester.pumpWidget(SplitTogetherApp(repository: repo));
      await tester.pumpAndSettle();
      await _tap(tester, find.text('開始聚餐分帳'));
      await _enter(tester, 'meal-amount', '2196');
      for (final id in [self, ming, an, chen]) {
        await _tap(tester, _key('meal-attendee-$id'));
      }
      await _tap(tester, _key('meal-payer-$self'));
      expect(_key('meal-payer-amount-$self'), findsNothing);
      await _tap(tester, find.text('新增付款人'));
      await _tap(tester, _key('meal-payer-$ming'));
      await _tap(tester, _key('meal-confirm-payers'));
      await _enter(tester, 'meal-payer-amount-$self', '600');
      await _enter(tester, 'meal-payer-amount-$ming', '1600');
      expect(find.text(r'找零 NT$4'), findsOneWidget);
      expect(tester.widget<FilledButton>(_key('meal-save')).onPressed, isNull);
      for (final id in change.keys) {
        await _tap(tester, _key('meal-change-$id'));
      }
      if (change.length > 1) {
        for (final entry in change.entries) {
          await _enter(
            tester,
            'meal-change-amount-${entry.key}',
            Money.input(entry.value),
          );
        }
      } else {
        expect(_key('meal-change-amount-${change.keys.single}'), findsNothing);
      }
      await _tap(tester, _key('meal-save'));

      final saved = (await repo.load()).quickMeals.single;
      expect(saved.payments, {self: 60000, ming: 160000});
      expect(saved.changeReceived, change);
      expect(saved.shares, {self: 54900, ming: 54900, an: 54900, chen: 54900});
      expect(saved.recordedAsPersonalExpense, isFalse);
      final summary = find.text('這餐你應收 ${Money.format(receivable)}');
      expect(summary, findsOneWidget);
      expect(find.text(r'你的餐費 NT$549'), findsOneWidget);
      await _tap(tester, find.text('記入我的支出'));
      expect(find.text('已記入我的支出'), findsOneWidget);
      expect(find.text(r'你的餐費 NT$549'), findsOneWidget);
      final data = await repo.load();
      final expenses = data.personalExpenses(saved.createdAt);
      expect(expenses.monthTotal, 54900);
      expect(expenses.meals.single.id, saved.id);

      if (other > 0) {
        expect(saved.balances[an], -55300);
        await _tap(tester, find.text('實付與找零明細'));
        expect(
          find.descendant(
            of: _key('meal-share-$an'),
            matching: find.text(r'自己的餐費 NT$549，加上拿到的找零 NT$4，共需補 NT$553'),
          ),
          findsOneWidget,
        );
      }
      if (change.length > 1) {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await _tap(tester, find.text('全部聚餐紀錄'));
        await _tap(tester, _key('meal-history-${saved.id}'));
        expect(summary, findsOneWidget);
        expect(find.text('已記入我的支出'), findsOneWidget);
        await _tap(tester, find.text('編輯這餐'));
        expect(_input(tester, 'meal-payer-amount-$self'), '600');
        expect(_input(tester, 'meal-payer-amount-$ming'), '1600');
        expect(_input(tester, 'meal-change-amount-$self'), '2');
        expect(_input(tester, 'meal-change-amount-$ming'), '2');
        await _enter(tester, 'meal-change-amount-$self', '1');
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('這餐還沒儲存'), findsOneWidget);
        await _tap(tester, find.text('放棄修改'));
        expect(summary, findsOneWidget);
        final unchanged = (await repo.load()).quickMeals.single;
        expect(unchanged.sameContents(data.quickMeals.single), isTrue);
        expect(unchanged.recordedAsPersonalExpense, isTrue);
      }
    });
  }
}
