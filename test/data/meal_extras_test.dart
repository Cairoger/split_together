import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:split_together/data/ledger_backup.dart';
import 'package:split_together/data/memory_repository.dart';
import 'package:split_together/data/repository.dart';
import 'package:split_together/data/sqlite_repository.dart';
import 'package:split_together/domain.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'ledger_backup_test.dart' show editDocument;

const self = quickMealSelfId;
final date = DateTime.utc(2026, 12, 1);

Future<QuickMeal> dinner(SplitRepository repo) async {
  final one = await repo.createFriend('小林');
  final two = await repo.createFriend('小林');
  final meal = QuickMeal(
    id: 'dinner',
    createdAt: date,
    total: 120000,
    people: {
      self: '我',
      one: '小林（1）',
      two: '小林（2）',
      quickMealGuestId('dinner', 1): '小安',
    },
    payerId: self,
  );
  await repo.saveQuickMeal(meal);
  return (await repo.load()).quickMeals.single;
}

void main() {
  sqfliteFfiInit();
  test('四人分 2,196 元，找零改給我只保留相符的收付款標記，餐費仍是 549 元', () async {
    final repo = MemorySplitRepository();
    final friend = await repo.createFriend('阿明');
    final meal = QuickMeal(
      id: 'hotpot',
      createdAt: date,
      total: 219600,
      people: {
        self: '我',
        friend: '阿明',
        quickMealGuestId('hotpot', 1): '小林',
        quickMealGuestId('hotpot', 2): '小安',
      },
      payments: {self: 60000, friend: 160000},
      changeReceived: {friend: 400},
    );
    await repo.saveQuickMeal(meal);
    await repo.setQuickMealPersonalExpense(meal.id, true);
    for (final t in meal.transfers) {
      await repo.setMealTransfer(meal, mealMark(meal, t), true);
    }
    final original = (await repo.load()).progressFor(meal);
    expect(original.amounts(incoming: true), (done: 5100, total: 5100));
    final next = meal.edited(
      total: meal.total,
      payments: meal.payments,
      people: meal.people,
      changeReceived: const {self: 400},
    );
    await repo.updateQuickMeal(meal, next);
    final data = await repo.load();
    final progress = data.progressFor(next);
    expect(progress.amounts(incoming: true), (done: 0, total: 4700));
    expect(progress.confirmedCount, 1);
    expect(
      progress.review.map((m) => m.amount),
      unorderedEquals([5100, 49800]),
    );
    expect(data.personalExpenses(date).monthTotal, 54900);
    expect(data.quickMeals.single.shares, meal.shares);
    expect(data.quickMeals.single.shareText, next.shareText);
  });

  for (final sqlite in [false, true]) {
    final label = sqlite ? 'SQLite' : '記憶體';
    SplitRepository create() => sqlite
        ? SqliteSplitRepository(
            factory: databaseFactoryFfi,
            path: inMemoryDatabasePath,
          )
        : MemorySplitRepository();

    test('$label 同一筆標記可重送、取消，記帳與分享仍用原金額，編輯不挪用舊標記', () async {
      final repo = create();
      addTearDown(repo.close);
      final meal = await dinner(repo);
      final first = mealMark(meal, meal.transfers.first);
      final second = mealMark(meal, meal.transfers[1]);
      await repo.setQuickMealPersonalExpense(meal.id, true);
      await Future.wait([
        repo.setMealTransfer(meal, first, true),
        repo.setMealTransfer(meal, second, true),
        repo.setMealTransfer(meal, first, true),
      ]);
      var data = await repo.load();
      expect(data.progressFor(meal).amounts(incoming: true), (
        done: 60000,
        total: 90000,
      ));
      expect(data.quickMeals.single.shareText, meal.shareText);
      expect(data.quickMeals.single.detailedShareText, meal.detailedShareText);
      expect(data.personalExpenses(date).monthTotal, 30000);
      expect(data.progressFor(meal).unfinished, isTrue);
      await repo.setMealTransfer(meal, second, false);
      expect((await repo.load()).progressFor(meal).confirmedCount, 1);
      final rename = meal.edited(
        title: '補上店名',
        total: meal.total,
        people: meal.people,
        payments: meal.payments,
        changeReceived: const {},
      );
      await repo.updateQuickMeal(meal, rename);
      expect((await repo.load()).progressFor(rename).confirmedCount, 1);
      final edited = rename.edited(
        total: 160000,
        people: meal.people,
        payments: {self: 160000},
        changeReceived: const {},
      );
      await repo.updateQuickMeal(rename, edited);
      await expectLater(
        repo.setMealTransfer(meal, second, true),
        throwsA(isA<QuickMealConflict>()),
      );
      await expectLater(
        repo.setMealTransfer(edited, first, true),
        throwsFormatException,
      );
      data = await repo.load();
      expect(data.progressFor(edited).review.single, first);
      expect(data.progressFor(edited).confirmedCount, 0);
      expect(data.personalExpenses(date).monthTotal, 40000);
      final file = await (await repo.createBackup(date)).encode();
      final backup = await LedgerBackup.decode(file);
      expect(backup.data.progressFor(edited).review.single, first);
      await repo.setMealTransfer(edited, first, false);
      expect((await repo.load()).mealExtras.marks, isEmpty);
      await repo.setMealTransfer(
        edited,
        mealMark(
          edited,
          edited.transfers.singleWhere((t) => t.fromId == first.fromId),
        ),
        true,
      );
      await repo.deleteQuickMeal(data.quickMeals.single);
      expect((await repo.load()).mealExtras.marks, isEmpty);
      expect((await repo.load()).quickMeals, isEmpty);
    });

    test('$label 頭像、組合以 ID 分開同名者，拒絕臨時及封存朋友，不碰原餐', () async {
      final repo = create();
      addTearDown(repo.close);
      final meal = await dinner(repo);
      final ids = meal.people.keys.toList();
      await Future.wait([
        repo.setAvatar(ids[1], const AvatarChoice(23, 5)),
        repo.setAvatar(self, const AvatarChoice(1, 0)),
        repo.saveMealPreset(
          name: '  午餐  ',
          memberIds: [self, ids[1], ids[1], ids[2]],
        ),
      ]);
      var data = await repo.load();
      final preset = data.mealPresets.single;
      expect(preset.name, '午餐');
      expect(preset.memberIds, ids.take(3));
      expect(data.avatars[ids[2]], isNull);
      expect(data.avatars[ids[1]]?.portrait, 23);
      await expectLater(
        repo.setAvatar(ids[2], const AvatarChoice(24, 0)),
        throwsFormatException,
      );
      await expectLater(
        repo.setAvatar(ids.last, const AvatarChoice(0, 0)),
        throwsFormatException,
      );
      await expectLater(
        repo.saveMealPreset(name: '晚餐', memberIds: [self, ids.last]),
        throwsFormatException,
      );
      await repo.archiveFriend(ids[1]);
      await expectLater(
        repo.saveMealPreset(name: '晚餐', memberIds: [self, ids[1]]),
        throwsFormatException,
      );
      await repo.saveMealPreset(
        id: preset.id,
        name: '晚餐',
        memberIds: [self, ids[2]],
      );
      data = await repo.load();
      expect(data.mealPresets.single.name, '晚餐');
      expect(data.mealPresets.single.id, preset.id);
      expect(data.quickMeals.single.sameContents(meal), isTrue);
      await repo.deleteMealPreset(preset.id);
      await repo.setAvatar(self, null);
      data = await repo.load();
      expect(data.avatars.keys, [ids[1]]);
      expect(data.mealPresets, isEmpty);
      expect(data.friends, hasLength(2));
    });
  }

  test('SQLite 關閉重開、格式 5 還原、舊版預設空標記，交易失敗不會部分刪除', () async {
    final dir = await Directory.systemTemp.createTemp('meal_extras_');
    final path = p.join(dir.path, 'sample.db');
    SqliteSplitRepository open(String path) =>
        SqliteSplitRepository(factory: databaseFactoryFfi, path: path);
    final source = open(path);
    final target = open(p.join(dir.path, 'restored.db'));
    addTearDown(() async {
      await source.close();
      await target.close();
      await dir.delete(recursive: true);
    });
    final meal = await dinner(source);
    final legacy = await LedgerBackup.decode(
      await (await source.createBackup(date)).encode(),
    );
    expect(legacy.data.mealExtras.isEmpty, isTrue);
    final friend = meal.people.keys.elementAt(1);
    await source.setAvatar(friend, const AvatarChoice(15, 2));
    await source.saveMealPreset(name: '週五', memberIds: [self, friend]);
    await source.archiveFriend(friend);
    for (final t in meal.transfers) {
      await source.setMealTransfer(meal, mealMark(meal, t), true);
    }
    await source.close();
    final saved = await source.load();
    expect(saved.progressFor(meal).unfinished, isFalse);
    final backup = await source.createBackup(date);
    final bytes = await backup.encode();
    final json = utf8.decode(bytes);
    expect(jsonDecode(json)['version'], 5);
    expect(json, isNot(contains('bankCode')));
    expect(json, isNot(contains('accountNumber')));
    await target.restoreBackup(await LedgerBackup.decode(bytes));
    await target.close();
    final restored = await target.load();
    expect(restored.quickMeals.single.sameContents(meal), isTrue);
    expect(restored.progressFor(meal).confirmedCount, 3);
    expect(restored.mealPresets.single.memberIds, [self, friend]);
    expect(restored.avatars[friend]?.color, 2);
    expect(restored.activeFriends.single.id, isNot(friend));
    await expectLater(target.restoreBackup(legacy), throwsFormatException);

    for (final corrupt in <void Function(dynamic)>[
      (m) => m['avatars'][friend]['bankCode'] = '000',
      (m) => m['avatars'][friend]['portrait'] = 24,
      (m) => m['presets'][0]['memberIds'] = [self, 'missing'],
      (m) => m['marks']['dinner'][0]['amountMinor'] = 0,
      (m) => m['marks']['dinner'][0]['toId'] = 'unknown',
      (m) => m['marks']['missing'] = m['marks']['dinner'],
    ]) {
      final invalid = await editDocument(
        backup.encode(),
        (doc) => corrupt(doc['data']['mealExtras']),
      );
      await expectLater(LedgerBackup.decode(invalid), throwsFormatException);
    }

    final db = await databaseFactoryFfi.openDatabase(path);
    await db.execute(
      "CREATE TRIGGER stop_delete BEFORE DELETE ON quick_meals BEGIN SELECT RAISE(ABORT,'fail'); END",
    );
    await expectLater(
      source.deleteQuickMeal(meal),
      throwsA(isA<DatabaseException>()),
    );
    final after = await source.load();
    expect(after.quickMeals, hasLength(1));
    expect(after.progressFor(meal).confirmedCount, 3);
  });
}
