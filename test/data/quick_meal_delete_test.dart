import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:split_together/data/memory_repository.dart';
import 'package:split_together/data/repository.dart';
import 'package:split_together/data/sqlite_repository.dart';
import 'package:split_together/domain.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final day = DateTime(2026, 11, 30);

Future<void> seed(SplitRepository repo) async {
  final friend = await repo.createFriend('小林');
  await repo.createGroup('旅行', '聚餐', ['小林']);
  for (final id in ['keep', 'remove']) {
    await repo.saveQuickMeal(
      QuickMeal(
        id: id,
        createdAt: day,
        mealDate: day,
        title: '火鍋',
        total: 60000,
        people: {quickMealSelfId: '我', friend: '小林'},
        payments: {quickMealSelfId: 30000, friend: 31000},
        changeReceived: {friend: 1000},
      ),
    );
    await repo.setQuickMealPersonalExpense(id, true);
  }
}

void main() {
  sqfliteFfiInit();
  for (final sqlite in [false, true]) {
    group(sqlite ? 'SQLite 刪除聚餐' : '記憶體刪除聚餐', () {
      late SplitRepository repo;
      late Directory dir;
      String path() => p.join(dir.path, 'meals.db');
      SqliteSplitRepository open() =>
          SqliteSplitRepository(factory: databaseFactoryFfi, path: path());
      setUp(() async {
        if (sqlite) {
          dir = await Directory.systemTemp.createTemp('split-meal-delete-');
        }
        repo = sqlite ? open() : MemorySplitRepository();
        await seed(repo);
      });
      tearDown(() async {
        await repo.close();
        if (sqlite) await dir.delete(recursive: true);
      });

      test('同日同名同金額只刪指定 ID 和該筆個人餐費，其他餐、朋友和群組保留', () async {
        final before = await repo.load();
        final target = before.quickMeals.singleWhere((m) => m.id == 'remove');
        final keep = before.quickMeals.singleWhere((m) => m.id == 'keep');
        expect(before.personalExpenses(day).monthTotal, 60000);
        await repo.deleteQuickMeal(target);
        if (sqlite) {
          await repo.close();
          repo = open();
        }
        final after = await repo.load();
        expect(after.quickMeals.single.sameContents(keep), isTrue);
        expect(after.lastSavedMeal!.id, 'keep');
        expect(after.personalExpenses(day).monthTotal, 30000);
        expect(after.personalExpenses(day).meals.single.id, 'keep');
        expect(after.friends.single.id, before.friends.single.id);
        expect(after.groups.single.id, before.groups.single.id);
        expect(
          after.groups.single.members.map((m) => m.id),
          before.groups.single.members.map((m) => m.id),
        );
        await expectLater(repo.deleteQuickMeal(target), throwsFormatException);
        expect((await repo.load()).quickMeals.single.id, 'keep');
        if (sqlite) {
          final db = await databaseFactoryFfi.openDatabase(path());
          expect(
            await db.query(
              'quick_meal_people',
              where: 'meal_id = ?',
              whereArgs: ['remove'],
            ),
            isEmpty,
          );
          expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
        }
      });

      test('確認後記帳狀態或聚餐內容已有變更時拒絕刪除', () async {
        final original = (await repo.load()).quickMeals.first;
        await repo.setQuickMealPersonalExpense(original.id, false);
        await expectLater(
          repo.deleteQuickMeal(original),
          throwsA(isA<QuickMealConflict>()),
        );
        final unrecorded = (await repo.load()).quickMeals.singleWhere(
          (m) => m.id == original.id,
        );
        final renamed = unrecorded.edited(
          title: '新名稱',
          total: unrecorded.total,
          people: unrecorded.people,
          payments: unrecorded.payments,
          changeReceived: unrecorded.changeReceived,
        );
        await repo.updateQuickMeal(unrecorded, renamed);
        await expectLater(
          repo.deleteQuickMeal(unrecorded),
          throwsA(isA<QuickMealConflict>()),
        );
        final latest = (await repo.load()).quickMeals.singleWhere(
          (m) => m.id == original.id,
        );
        expect(latest.title, '新名稱');
        await repo.deleteQuickMeal(latest);
        expect((await repo.load()).personalExpenses(day).monthTotal, 30000);
      });

      if (sqlite) {
        test('刪除寫入失敗回滾，重開後保留完整明細及個人支出，可重新刪除', () async {
          final original = (await repo.load()).quickMeals.first;
          final db = await databaseFactoryFfi.openDatabase(path());
          await db.execute(
            "CREATE TRIGGER fail_delete AFTER DELETE ON quick_meals BEGIN SELECT RAISE(FAIL, '模擬刪除失敗'); END",
          );
          await expectLater(
            repo.deleteQuickMeal(original),
            throwsA(isA<DatabaseException>()),
          );
          await repo.close();
          repo = open();
          final data = await repo.load();
          expect(data.quickMeals, hasLength(2));
          final recovered = data.quickMeals.singleWhere(
            (m) => m.id == original.id,
          );
          expect(recovered.sameContents(original), isTrue);
          expect(recovered.recordedAsPersonalExpense, isTrue);
          expect(data.personalExpenses(day).monthTotal, 60000);
          final reopened = await databaseFactoryFfi.openDatabase(path());
          await reopened.execute('DROP TRIGGER fail_delete');
          await repo.deleteQuickMeal(recovered);
          expect((await repo.load()).personalExpenses(day).monthTotal, 30000);
        });
      }
    });
  }
}
