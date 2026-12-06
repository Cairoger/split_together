import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:split_together/data/ledger_backup.dart';
import 'package:split_together/data/memory_repository.dart';
import 'package:split_together/data/repository.dart';
import 'package:split_together/data/schema.dart';
import 'package:split_together/data/sqlite_repository.dart';
import 'package:split_together/domain.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const self = quickMealSelfId;
final dinnerDate = DateTime.utc(2026, 9, 30, 13, 12, 0, 0, 123);
final guest1 = quickMealGuestId('meal', 1);
final guest2 = quickMealGuestId('meal', 2);
final guest3 = quickMealGuestId('meal', 3);
final four = {self: '我', guest1: '甲', guest2: '乙', guest3: '丙'};

QuickMeal dinner() => QuickMeal(
  id: 'meal',
  createdAt: dinnerDate,
  total: 120000,
  people: four,
  payerId: guest1,
);

Future<QuickMeal> recorded(SplitRepository repo, QuickMeal meal) async {
  await repo.saveQuickMeal(meal);
  await repo.setQuickMealPersonalExpense(meal.id, true);
  return (await repo.load()).quickMeals.singleWhere((m) => m.id == meal.id);
}

void main() {
  sqfliteFfiInit();
  for (final sqlite in [true, false]) {
    group(sqlite ? 'SQLite 編輯' : '記憶體編輯', () {
      late SplitRepository repo;
      late Directory directory;
      SplitRepository open(String file) => sqlite
          ? SqliteSplitRepository(
              factory: databaseFactoryFfi,
              path: p.join(directory.path, file),
            )
          : MemorySplitRepository();

      setUp(() async {
        if (sqlite) {
          directory = await Directory.systemTemp.createTemp('meal-edit-');
        }
        repo = open('source.db');
      });
      tearDown(() async {
        await repo.close();
        if (sqlite) await directory.delete(recursive: true);
      });

      test('補記 11/30 只移動記帳月份，保留建立時間、尾差、結算和原 ID，改名與清除不影響分享', () async {
        final day = DateTime(2026, 12, 1);
        final november = DateTime(2026, 11, 30);
        final original = await recorded(
          repo,
          QuickMeal(
            id: 'meal',
            createdAt: day,
            mealDate: day,
            total: 219600,
            people: four,
            payments: {self: 60000, guest1: 160000},
            changeReceived: {guest1: 400},
          ),
        );
        QuickMeal change(QuickMeal meal, String title) => meal.edited(
          total: meal.total,
          people: meal.people,
          payments: meal.payments,
          changeReceived: meal.changeReceived,
          mealDate: november,
          title: title,
        );
        final named = change(original, '  火鍋  ');
        await repo.updateQuickMeal(original, named);
        if (sqlite) {
          await repo.close();
          repo = open('source.db');
        }
        final data = await repo.load();
        final saved = data.quickMeals.single;
        expect(saved.id, original.id);
        expect(saved.createdAt, original.createdAt);
        expect(saved.savedAt, original.savedAt);
        expect(saved.mealDate, november);
        expect(saved.displayTitle, '火鍋');
        expect(saved.shares, original.shares);
        expect(saved.hasSameSettlement(original), isTrue);
        expect(saved.shareText, startsWith('2026/11/30'));
        expect(saved.shareText, isNot(contains('火鍋')));
        expect(data.personalExpenses(day, monthOnly: true).meals, isEmpty);
        expect(data.personalExpenses(november).monthTotal, 54900);

        final backup = await repo.createBackup(day);
        final target = open('restored.db');
        addTearDown(target.close);
        await target.restoreBackup(
          await LedgerBackup.decode(await backup.encode()),
        );
        final restored = (await target.load()).quickMeals.single;
        expect(restored.sameContents(saved), isTrue);
        expect(restored.savedAt, isNull);
        expect(restored.recordedAsPersonalExpense, isTrue);

        final renamed = change(saved, '晚餐');
        await repo.updateQuickMeal(saved, renamed);
        await expectLater(
          repo.updateQuickMeal(saved, change(saved, '舊資料')),
          throwsA(isA<QuickMealConflict>()),
        );
        await repo.updateQuickMeal(renamed, change(renamed, '  '));
        final cleared = (await repo.load()).quickMeals.single;
        expect(cleared.displayTitle, '快速聚餐');
        expect(cleared.shareText, saved.shareText);
        expect(cleared.recordedAsPersonalExpense, isTrue);
      });

      test('防重比對用餐日、首次儲存時間與穩定 ID，不看姓名、順序或建立時間；編輯與重試不刷新時間', () async {
        final b = await repo.createFriend('同名');
        final c = await repo.createFriend('同名');
        final d = await repo.createFriend('朋友');
        final created = DateTime.utc(2020);
        await repo.saveQuickMeal(
          QuickMeal(
            id: 'other',
            createdAt: DateTime.utc(2021),
            total: 60000,
            people: {self: '我', b: '同名'},
            payerId: self,
          ),
        );
        final original = QuickMeal(
          id: 'original',
          createdAt: created,
          mealDate: DateTime(2019),
          total: 219600,
          people: {self: '我', b: '同名', c: '同名', d: '朋友'},
          payments: {self: 60000, b: 160000},
          changeReceived: {b: 400},
        );
        final before = DateTime.now().toUtc();
        await repo.saveQuickMeal(original);
        final saved = (await repo.load()).lastSavedMeal!;
        final stamp = saved.savedAt!;
        expect(stamp.isBefore(before), isFalse);
        expect(saved.id, original.id);
        await repo.saveQuickMeal(original);
        await repo.updateQuickMeal(
          original,
          original.edited(
            total: original.total,
            people: original.people,
            payments: original.payments,
            changeReceived: original.changeReceived,
            title: '聚餐',
          ),
        );
        if (sqlite) {
          await repo.close();
          repo = open('source.db');
        }
        final data = await repo.load();
        expect(data.quickMeals.first.id, 'other');
        expect(data.lastSavedMeal!.savedAt, stamp);
        QuickMeal draft({
          DateTime? day,
          String? receiver,
          String? payer,
          String? fourth,
          int extra = 0,
        }) => QuickMeal(
          id: 'new',
          createdAt: DateTime.utc(2030),
          mealDate: day ?? DateTime(2019),
          total: 219600 + extra,
          people: {fourth ?? d: '改名', c: '同名', b: '同名', self: '我'},
          payments: {payer ?? b: 160000 + extra, self: 60000},
          changeReceived: {receiver ?? b: 400},
        );
        expect(data.recentDuplicate(draft(), now: stamp)?.id, original.id);
        expect(
          data.recentDuplicate(draft(day: DateTime(2019, 1, 2)), now: stamp),
          isNull,
        );
        // 舊資料未指定日期，以建立時間的本地年月日與新草稿比對。
        final legacy = data.quickMeals.first;
        final explicit = QuickMeal(
          id: 'new-same-day',
          createdAt: DateTime(2030),
          mealDate: legacy.createdAt.toLocal(),
          total: legacy.total,
          people: legacy.people,
          payerId: self,
        );
        expect(legacy.explicitMealDate, isNull);
        expect(data.recentDuplicate(explicit, now: stamp)?.id, legacy.id);
        expect(
          data
              .recentDuplicate(
                draft(),
                now: stamp.add(const Duration(minutes: 5)),
              )
              ?.id,
          original.id,
        );
        expect(
          data.recentDuplicate(
            draft(),
            now: stamp.add(const Duration(minutes: 5, microseconds: 1)),
          ),
          isNull,
        );
        expect(
          data.recentDuplicate(
            draft(),
            now: stamp.subtract(const Duration(seconds: 1)),
          ),
          isNull,
        );
        expect(data.recentDuplicate(original, now: stamp), isNull);
        expect(data.recentDuplicate(draft(receiver: c), now: stamp), isNull);
        expect(data.recentDuplicate(draft(payer: c), now: stamp), isNull);
        expect(data.recentDuplicate(draft(extra: 1), now: stamp), isNull);
        expect(
          data.recentDuplicate(
            draft(fourth: quickMealGuestId('new', 1)),
            now: stamp,
          ),
          isNull,
        );
        final backup = await repo.createBackup(stamp);
        expect(backup.data.recentDuplicate(draft(), now: stamp), isNull);
      });

      test('改領找零的人，保留封存朋友與原姓名；重開及備份往返仍是同一餐、同一份支出', () async {
        final b = await repo.createFriend('小林');
        final meal = QuickMeal(
          id: 'meal',
          createdAt: dinnerDate,
          total: 219600,
          people: {self: '我', b: '小林', guest1: '臨時甲', guest2: '臨時乙'},
          payments: {self: 60000, b: 160000},
          changeReceived: {b: 400},
        );
        final original = await recorded(repo, meal);
        await repo.renameFriend(b, '林先生');
        await repo.archiveFriend(b);
        await repo.saveQuickMeal(
          QuickMeal(
            id: 'later',
            createdAt: dinnerDate.add(const Duration(days: 1)),
            total: 2,
            people: {self: '我', quickMealGuestId('later', 1): '臨時甲'},
            payerId: self,
          ),
        );
        expect(original.balances[self], 5100);
        final next = original.edited(
          total: original.total,
          people: {...original.people, b: '林先生'},
          payments: original.payments,
          changeReceived: {self: 400},
        );
        await repo.updateQuickMeal(original, next);
        // 同一次確認重送，不得新增一餐或蓋掉記帳狀態。
        await repo.updateQuickMeal(original, next);

        final otherArchive = await repo.createFriend('同名');
        await repo.archiveFriend(otherArchive);
        final bad = next.edited(
          total: next.total,
          payments: next.payments,
          changeReceived: next.changeReceived,
          people: {...next.people, otherArchive: '同名'},
        );
        await expectLater(
          repo.updateQuickMeal(next, bad),
          throwsFormatException,
        );

        await repo.close();
        final decoded = await LedgerBackup.decode(
          await (await repo.createBackup(dinnerDate)).encode(),
        );
        final restored = open('restored.db');
        addTearDown(restored.close);
        await restored.restoreBackup(decoded);
        for (final source in [repo, restored]) {
          final data = await source.load();
          expect(data.quickMeals.map((m) => m.id), ['later', 'meal']);
          final saved = data.quickMeals.last;
          expect(saved.createdAt, dinnerDate);
          expect(saved.balances[self], 4700);
          expect(saved.selfShare, 54900);
          expect(saved.recordedAsPersonalExpense, isTrue);
          expect(saved.people, original.people);
          expect(saved.shareText, next.shareText);
          expect(saved.changeReceived, {self: 400});
          expect(data.personalExpenses(dinnerDate).monthTotal, 54900);
          expect(data.personalExpenses(dinnerDate).meals.single.id, saved.id);
          expect(data.activeFriends, isEmpty);
          expect(data.friends.map((f) => f.id), containsAll([b, otherArchive]));
          expect(data.friends, hasLength(2));
        }
      });

      test('更新總額後本人份額 300→400；移除本人只取消個人支出', () async {
        final original = await recorded(repo, dinner());
        final next = original.edited(
          total: 160000,
          people: four,
          payments: {guest1: 160000},
          changeReceived: {},
        );
        expect(original.selfShare, 30000);
        await repo.updateQuickMeal(original, next);
        var data = await repo.load();
        expect(data.quickMeals.single.id, original.id);
        expect(data.personalExpenses(dinnerDate).meals, hasLength(1));
        expect(data.personalExpenses(dinnerDate).monthTotal, 40000);

        final withoutSelf = next.edited(
          total: next.total,
          people: Map.of(four)..remove(self),
          payments: next.payments,
          changeReceived: {},
        );
        await repo.updateQuickMeal(next, withoutSelf);
        data = await repo.load();
        expect(data.quickMeals.single.recordedAsPersonalExpense, isFalse);
        expect(data.quickMeals.single.people.containsKey(self), isFalse);
        expect(data.personalExpenses(dinnerDate).meals, isEmpty);
        final readd = withoutSelf.edited(
          total: next.total,
          people: four,
          payments: next.payments,
          changeReceived: {},
        );
        await repo.updateQuickMeal(withoutSelf, readd);
        expect(
          (await repo.load()).quickMeals.single.recordedAsPersonalExpense,
          isFalse,
        );
      });

      test('從歷史快照只換付款人保留尾差；舊編輯不可覆蓋已儲存的新內容', () async {
        final old = QuickMeal.recorded(
          id: 'meal',
          createdAt: dinnerDate,
          total: 601,
          payerId: self,
          people: {guest1: '同名', self: '同名'},
          shares: {self: 301, guest1: 300},
        );
        await repo.saveQuickMeal(old);
        final paidByGuest = old.edited(
          total: old.total,
          people: old.people,
          payments: {guest1: old.total},
          changeReceived: {},
        );
        await repo.updateQuickMeal(old, paidByGuest);
        final stale = old.edited(
          total: 700,
          people: old.people,
          payments: {self: 700},
          changeReceived: {},
        );
        await expectLater(
          repo.updateQuickMeal(old, stale),
          throwsFormatException,
        );
        final saved = (await repo.load()).quickMeals.single;
        expect(saved.transfers.single.amount, 301);
        expect(saved.transfers.single.fromId, self);
        expect(saved.shares, old.shares);
        expect(saved.recordedAsPersonalExpense, isFalse);
      });

      test('編輯中記帳的餐不可在未提示時移出支出，也不能覆蓋稍後取消的記帳狀態', () async {
        final original = dinner();
        await repo.saveQuickMeal(original);
        final withoutSelf = original.edited(
          total: original.total,
          people: Map.of(four)..remove(self),
          payments: original.payments,
          changeReceived: {},
        );
        await repo.setQuickMealPersonalExpense(original.id, true);
        await expectLater(
          repo.updateQuickMeal(original, withoutSelf),
          throwsFormatException,
        );
        final marked = (await repo.load()).quickMeals.single;
        expect(marked.selfShare, 30000);
        expect(marked.recordedAsPersonalExpense, isTrue);
        final updated = marked.edited(
          total: 160000,
          people: four,
          payments: {guest1: 160000},
          changeReceived: {},
        );
        await repo.setQuickMealPersonalExpense(marked.id, false);
        await repo.updateQuickMeal(marked, updated);
        expect(
          (await repo.load()).quickMeals.single.recordedAsPersonalExpense,
          isFalse,
        );
      });
    });
  }

  test('SQLite v6 舊餐升級不回填日期或儲存時間，改名保留原本地日期及既有尾差', () async {
    final directory = await Directory.systemTemp.createTemp('meal-v6-');
    addTearDown(() => directory.delete(recursive: true));
    final path = p.join(directory.path, 'ledger.db');
    final old = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 6,
        onCreate: (db, version) => migrateLedger(db, 0, version),
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      ),
    );
    await old.transaction((tx) async {
      await tx.insert('quick_meals', {
        'id': 'old',
        'created_at': dinnerDate.microsecondsSinceEpoch,
        'total_minor': 601,
        'payer_id': self,
        'recorded_as_personal_expense': 1,
      });
      for (final (id, share) in [
        (self, 301),
        (quickMealGuestId('old', 1), 300),
      ]) {
        await tx.insert('quick_meal_people', {
          'meal_id': 'old',
          'person_id': id,
          'name': id == self ? '我' : '朋友',
          'share_minor': share,
          'paid_minor': id == self ? 601 : 0,
        });
      }
    });
    await old.close();
    final repo = SqliteSplitRepository(factory: databaseFactoryFfi, path: path);
    addTearDown(repo.close);
    final original = (await repo.load()).lastSavedMeal!;
    expect(original.savedAt, isNull);
    expect(original.explicitMealDate, isNull);
    expect(shortDate(original.mealDate), shortDate(dinnerDate));
    await repo.updateQuickMeal(
      original,
      original.edited(
        total: 601,
        people: original.people,
        payments: original.payments,
        changeReceived: {},
        mealDate: original.mealDate,
        title: '舊餐',
      ),
    );
    final saved = (await repo.load()).quickMeals.single;
    expect(saved.savedAt, isNull);
    expect(saved.explicitMealDate, isNull);
    expect(saved.createdAt, dinnerDate);
    expect(saved.selfShare, 301);
    expect(saved.recordedAsPersonalExpense, isTrue);
  });

  test('SQLite 編輯途中寫入失敗要回滾表頭、支出及所有人明細，同一草稿可重試', () async {
    final directory = await Directory.systemTemp.createTemp(
      'meal-edit-rollback-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final path = p.join(directory.path, 'ledger.db');
    final repo = SqliteSplitRepository(factory: databaseFactoryFfi, path: path);
    addTearDown(repo.close);
    final original = await recorded(repo, dinner());
    final next = original.edited(
      total: 80000,
      people: Map.of(four)..remove(self),
      payments: {guest2: 80000},
      changeReceived: {},
    );
    final db = await databaseFactoryFfi.openDatabase(path);
    await db.execute(
      """CREATE TRIGGER reject_edited_person BEFORE INSERT ON quick_meal_people
      WHEN NEW.person_id = '@guest:meal:3' BEGIN SELECT RAISE(ABORT, '測試編輯失敗'); END""",
    );
    await expectLater(
      repo.updateQuickMeal(original, next),
      throwsA(isA<DatabaseException>()),
    );
    final beforeRetry = (await repo.load()).quickMeals.single;
    expect(beforeRetry.sameContents(original), isTrue);
    expect(beforeRetry.recordedAsPersonalExpense, isTrue);
    await db.execute('DROP TRIGGER reject_edited_person');
    await repo.updateQuickMeal(original, next);
    await repo.close();
    final saved = (await repo.load()).quickMeals.single;
    expect(saved.sameContents(next), isTrue);
    expect(saved.recordedAsPersonalExpense, isFalse);
  });
}
