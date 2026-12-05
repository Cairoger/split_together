import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:split_together/data/memory_repository.dart';
import 'package:split_together/domain.dart';
import 'package:split_together/screens/quick_meal_screen.dart';
import 'package:split_together/state.dart';

const self = quickMealSelfId;
final date = DateTime.utc(2026, 7, 13);
Finder byKey(String key) => find.byKey(ValueKey(key));

class _FailOnce extends MemorySplitRepository {
  int updates = 0;

  @override
  Future<void> updateQuickMeal(QuickMeal original, QuickMeal updated) async {
    updates++;
    if (updates == 1) throw StateError('測試儲存失敗');
    await super.updateQuickMeal(original, updated);
  }
}

Future<void> openEditor(WidgetTester tester, MemorySplitRepository repo) async {
  final controller = AppController(repo);
  await controller.initialize();
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    AppScope(
      controller: controller,
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              child: const Text('開啟測試紀錄'),
              onPressed: () => Navigator.of(context).push<QuickMeal>(
                MaterialPageRoute(
                  builder: (_) => QuickMealScreen(
                    originalMeal: controller.data.quickMeals.single,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await click(tester, find.text('開啟測試紀錄'));
}

Future<void> reveal(WidgetTester tester, Finder target) async {
  if (target.evaluate().isEmpty) {
    final scroll = find
        .descendant(
          of: find.byType(ListView).first,
          matching: find.byType(Scrollable),
        )
        .first;
    final position = tester.state<ScrollableState>(scroll).position;
    position.jumpTo(position.minScrollExtent);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(target, 180, scrollable: scroll);
  }
  await Scrollable.ensureVisible(tester.element(target), alignment: 0.5);
  await tester.pumpAndSettle();
}

Future<void> click(WidgetTester tester, Finder target) async {
  await reveal(tester, target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> enter(WidgetTester tester, Finder target, String text) async {
  await reveal(tester, target);
  await tester.enterText(target, text);
  await tester.pumpAndSettle();
}

Future<String> fieldValue(WidgetTester tester, String key) async {
  final field = byKey(key);
  await reveal(tester, field);
  return tester
      .widget<EditableText>(
        find.descendant(of: field, matching: find.byType(EditableText)),
      )
      .controller
      .text;
}

Future<QuickMeal> saveFour(MemorySplitRepository repo) async {
  final people = {
    self: '當時的我',
    for (var i = 1; i <= 3; i++) quickMealGuestId('old', i): '臨時 $i',
  };
  final meal = QuickMeal(
    id: 'old',
    createdAt: date,
    total: 120000,
    people: people,
    payerId: quickMealGuestId('old', 1),
  );
  await repo.saveQuickMeal(meal);
  await repo.setQuickMealPersonalExpense('old', true);
  return (await repo.load()).quickMeals.single;
}

class _ReadFailure extends MemorySplitRepository {
  bool failRead = false;
  int writes = 0;
  @override
  Future<void> updateQuickMeal(QuickMeal original, QuickMeal updated) async {
    await super.updateQuickMeal(original, updated);
    writes++;
    failRead = true;
  }

  @override
  Future<AppData> load() async {
    if (failRead) throw StateError('測試讀取失敗');
    return super.load();
  }
}

void main() {
  testWidgets('舊餐只比較實際內容，未動或等額改回原值直接返回，找零異動則先保護', (tester) async {
    final repo = MemorySplitRepository();
    final guest = quickMealGuestId('old', 1);
    final original = QuickMeal(
      id: 'old',
      createdAt: date,
      total: 219600,
      people: {self: '我', guest: '小林'},
      payments: {self: 60000, guest: 160000},
      changeReceived: {guest: 400},
    );
    await repo.saveQuickMeal(original);
    await openEditor(tester, repo);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await click(tester, find.text('開啟測試紀錄'));
    await click(tester, byKey('meal-change-$guest'));
    await click(tester, byKey('meal-change-$self'));
    await click(tester, find.byType(BackButton));
    expect(find.text('這餐還沒儲存'), findsOneWidget);
    await click(tester, find.text('繼續填寫'));
    await reveal(tester, byKey('meal-change-$self'));
    expect(
      tester.widget<CheckboxListTile>(byKey('meal-change-$self')).value,
      isTrue,
    );
    expect(await fieldValue(tester, 'meal-payer-amount-$guest'), '1600');
    await click(tester, byKey('meal-change-$self'));
    await click(tester, byKey('meal-change-$guest'));
    await enter(tester, byKey('meal-payer-amount-$guest'), '1,600.00');
    await enter(tester, byKey('meal-amount'), r'NT$2,196');
    await click(tester, find.byType(BackButton));
    expect(find.text('這餐還沒儲存'), findsNothing);
    expect(find.text('開啟測試紀錄'), findsOneWidget);
    expect(
      (await repo.load()).quickMeals.single.sameContents(original),
      isTrue,
    );
  });

  testWidgets('寫入成功但重讀失敗只重新讀取，不再寫入', (tester) async {
    final repo = _ReadFailure();
    await saveFour(repo);
    await openEditor(tester, repo);
    await enter(tester, byKey('meal-amount'), '1600');
    await click(tester, byKey('meal-save'));
    await click(tester, find.text('確認更新'));
    expect(find.textContaining('這餐已儲存'), findsOneWidget);
    expect(find.text('再試一次'), findsNothing);
    await click(tester, find.text('重新讀取'));
    repo.failRead = false;
    await click(tester, find.text('重新讀取'));
    expect(repo.writes, 1);
    expect((await repo.load()).quickMeals.single.total, 160000);
  });

  testWidgets('編輯衝突不覆蓋，查看最新版前可取消並保留草稿', (tester) async {
    final repo = MemorySplitRepository();
    final old = await saveFour(repo);
    await openEditor(tester, repo);
    await enter(tester, byKey('meal-amount'), '1600');
    final newer = old.edited(
      total: 200000,
      people: old.people,
      payments: {old.payerId!: 200000},
      changeReceived: {},
    );
    await repo.updateQuickMeal(old, newer);
    await click(tester, byKey('meal-save'));
    await click(tester, find.text('確認更新'));
    expect(find.text('這餐已有更新'), findsOneWidget);
    expect(find.text('再試一次'), findsNothing);
    await click(tester, find.text('查看最新版'));
    await click(tester, find.text('取消'));
    expect(await fieldValue(tester, 'meal-amount'), '1600');
    await click(tester, find.text('查看最新版'));
    await click(tester, find.text('捨棄修改並查看'));
    expect(find.text('開啟測試紀錄'), findsOneWidget);
    expect((await repo.load()).quickMeals.single.total, 200000);
    await click(tester, find.text('開啟測試紀錄'));
    expect(await fieldValue(tester, 'meal-amount'), '2000');
  });

  testWidgets('編輯帶入封存朋友、歷史姓名、臨時名單及多人交付與分拿，新增臨時人不撞號', (tester) async {
    final repo = MemorySplitRepository();
    final friend = await repo.createFriend('小林');
    final g1 = quickMealGuestId('old', 1);
    final g3 = quickMealGuestId('old', 3);
    final original = QuickMeal(
      id: 'old',
      createdAt: date,
      total: 219600,
      people: {self: '我的舊名', friend: '小林', g1: '小安', g3: '小晴'},
      payments: {self: 60000, friend: 160000},
      changeReceived: {g1: 150, friend: 250},
    );
    await repo.saveQuickMeal(original);
    await repo.renameFriend(friend, '小林新名');
    await repo.archiveFriend(friend);
    await repo.setDefaultName('我的新名');
    final namesake = await repo.createFriend('小林');
    await openEditor(tester, repo);
    expect(await fieldValue(tester, 'meal-amount'), '2196');
    for (final person in original.people.entries) {
      final chip = byKey('meal-attendee-${person.key}');
      await reveal(tester, chip);
      expect(tester.widget<FilterChip>(chip).selected, isTrue);
      expect(
        find.descendant(of: chip, matching: find.text(person.value)),
        findsOneWidget,
      );
    }
    final newFriend = byKey('meal-attendee-$namesake');
    await reveal(tester, newFriend);
    expect(tester.widget<FilterChip>(newFriend).selected, isFalse);
    expect(
      find.descendant(of: newFriend, matching: find.text('小林（朋友 1）')),
      findsOneWidget,
    );
    expect(await fieldValue(tester, 'meal-payer-amount-$self'), '600');
    expect(await fieldValue(tester, 'meal-payer-amount-$friend'), '1600');
    expect(
      await fieldValue(tester, 'meal-change-amount-$g1'),
      Money.input(150),
    );
    expect(
      await fieldValue(tester, 'meal-change-amount-$friend'),
      Money.input(250),
    );
    // 找零沒分完或交付不足時不能進入儲存確認。
    await enter(tester, byKey('meal-change-amount-$g1'), '1');
    expect(tester.widget<FilledButton>(byKey('meal-save')).onPressed, isNull);
    await enter(tester, byKey('meal-change-amount-$g1'), '1.50');
    await enter(tester, byKey('meal-payer-amount-$friend'), '1500');
    expect(tester.widget<FilledButton>(byKey('meal-save')).onPressed, isNull);
    await enter(tester, byKey('meal-payer-amount-$friend'), '1600');
    await click(tester, byKey('meal-change-$friend'));

    await click(tester, byKey('meal-add-guest'));
    await enter(
      tester,
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '小安',
    );
    await click(tester, find.widgetWithText(FilledButton, '儲存'));
    await click(tester, byKey('meal-save'));
    expect(find.text('確認更新這餐'), findsOneWidget);
    await click(tester, find.text('確認更新'));
    final data = await repo.load();
    final updated = data.quickMeals.single;
    for (final entry in original.people.entries) {
      expect(updated.people[entry.key], entry.value);
    }
    expect(updated.people, hasLength(5));
    expect(updated.people.values, contains('小安（臨時 1）'));
    expect(updated.people.containsKey(namesake), isFalse);
    expect(updated.changeReceived, {friend: 400});
    expect(updated.payments, original.payments);
    expect(updated.recordedAsPersonalExpense, isFalse);
    expect(data.friends.map((f) => f.id), unorderedEquals([friend, namesake]));
    expect(data.friends.singleWhere((f) => f.id == friend).isArchived, isTrue);
  });

  testWidgets('取消預覽、返回表單與放棄編輯皆保留原帳；確認寫入失敗可重試', (tester) async {
    final repo = _FailOnce();
    final old = await saveFour(repo);
    await openEditor(tester, repo);
    await enter(tester, byKey('meal-amount'), '1600');
    await click(tester, byKey('meal-save'));
    final dialog = find.byType(AlertDialog);
    expect(find.text(r'當時的我 → 臨時 1　NT$400'), findsNothing);
    await click(tester, find.text('更新後的轉帳清單'));
    expect(
      find.descendant(of: dialog, matching: find.text(r'當時的我 → 臨時 1　NT$400')),
      findsOneWidget,
    );
    expect((await repo.load()).personalExpenses(date).monthTotal, 30000);
    await click(tester, find.text('返回修改'));
    expect(await fieldValue(tester, 'meal-amount'), '1600');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('這餐還沒儲存'), findsOneWidget);
    await click(tester, find.text('放棄修改'));
    expect(repo.updates, 0);
    final unchanged = (await repo.load()).quickMeals.single;
    expect(unchanged.shareText, old.shareText);
    expect(unchanged.recordedAsPersonalExpense, isTrue);

    await click(tester, find.text('開啟測試紀錄'));
    expect(await fieldValue(tester, 'meal-amount'), '1200');
    await enter(tester, byKey('meal-amount'), '1600');
    await click(tester, byKey('meal-save'));
    await click(tester, find.text('確認更新'));
    expect(find.textContaining('輸入已保留'), findsOneWidget);
    expect(await fieldValue(tester, 'meal-amount'), '1600');
    final failed = await repo.load();
    expect(failed.quickMeals.single.shareText, old.shareText);
    expect(failed.personalExpenses(date).monthTotal, 30000);
    await click(tester, byKey('meal-save'));
    await click(tester, find.text('確認更新'));
    final data = await repo.load();
    expect(repo.updates, 2);
    expect(data.quickMeals.single.id, old.id);
    expect(data.quickMeals.single.createdAt, old.createdAt);
    expect(data.personalExpenses(date).monthTotal, 40000);
    expect(find.text('開啟測試紀錄'), findsOneWidget);
  });

  testWidgets('已儲存的多人分拿找零即使超過單筆輸入上限也可完整帶入', (tester) async {
    final repo = MemorySplitRepository();
    final first = quickMealGuestId('old', 1);
    final second = quickMealGuestId('old', 2);
    const large = Money.maxMinor * 2 - 200;
    final original = QuickMeal(
      id: 'old',
      createdAt: date,
      total: 100,
      people: {self: '我', first: '小林', second: '小安'},
      payments: {self: Money.maxMinor, first: Money.maxMinor},
      changeReceived: {first: large, second: 100},
    );
    await repo.saveQuickMeal(original);
    await openEditor(tester, repo);
    expect(
      await fieldValue(tester, 'meal-change-amount-$first'),
      Money.input(large),
    );
    await click(tester, byKey('meal-save'));
    expect(find.text('確認更新這餐'), findsOneWidget);
    await click(tester, find.text('確認更新'));
    final saved = (await repo.load()).quickMeals.single;
    expect(saved.changeReceived, original.changeReceived);
    expect(saved.shareText, original.shareText);
  });

  for (final removeSelf in [true, false]) {
    testWidgets('${removeSelf ? '取消本人出席' : '本人分到零'}須先提示將移出支出，確認才移除', (
      tester,
    ) async {
      final repo = MemorySplitRepository();
      await saveFour(repo);
      await openEditor(tester, repo);
      if (removeSelf) {
        await click(tester, byKey('meal-attendee-$self'));
      } else {
        await enter(tester, byKey('meal-amount'), '0.01');
      }
      await click(tester, byKey('meal-save'));
      expect(find.textContaining('這餐會從「我的支出」移除'), findsOneWidget);
      expect((await repo.load()).personalExpenses(date).monthTotal, 30000);
      await click(tester, find.text('確認更新'));
      final result = await repo.load();
      expect(result.quickMeals.single.people.containsKey(self), !removeSelf);
      expect(result.quickMeals.single.recordedAsPersonalExpense, isFalse);
      expect(result.personalExpenses(date).meals, isEmpty);
    });
  }
}
