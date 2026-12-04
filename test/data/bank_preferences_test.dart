import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:split_together/bank_apps.dart';
import 'package:split_together/data/ledger_backup.dart';
import 'package:split_together/data/sqlite_repository.dart';
import 'package:split_together/screens/bank_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  final first = bankApps.first;
  final second = bankApps[1];
  late String path;
  late SqliteSplitRepository repo;

  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final dir = await Directory.systemTemp.createTemp('split-bank-test-');
    addTearDown(() => dir.delete(recursive: true));
    path = p.join(dir.path, 'ledger.db');
    repo = SqliteSplitRepository(factory: databaseFactoryFfi, path: path);
    addTearDown(repo.close);
  });

  test('常用與預設銀行重開後仍在，移除預設只保留其他選擇', () async {
    await repo.setBankApp(second, favorites: [first.id, second.id]);
    await repo.close();
    var data = await repo.load();
    expect(data.bankApp?.id, second.id);
    expect(data.favoriteBankIds, [first.id, second.id]);
    expect(data.selectedBank, second);
    expect(data.favorites, [first, second]);

    await repo.setBankApp(null, favorites: [first.id]);
    await repo.close();
    data = await repo.load();
    expect(data.selectedBank, isNull);
    expect(data.favorites, [first]);

    await repo.setBankApp(null);
    await repo.close();
    expect((await repo.load()).favorites, isEmpty);
  });

  test('Android 舊版單一偏好僅沿用可對應的 ID，顯示內建名稱', () async {
    await repo.load();
    for (final id in [first.id, 'test.unknown']) {
      await repo.close();
      final db = await databaseFactoryFfi.openDatabase(path);
      try {
        await db.insert('app_settings', {
          'key': 'bank_app',
          'value': jsonEncode({'id': id, 'label': '舊名稱'}),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      } finally {
        await db.close();
      }
      final data = await repo.load();
      expect(data.bankApp?.id, id);
      expect(data.selectedBank, id == first.id ? first : null);
      expect(data.favorites, id == first.id ? [first] : isEmpty);
    }
  });

  test('選銀行不改變匯出檔，還原保留目標裝置的偏好', () async {
    await repo.createGroup('測試旅行', '旅遊', []);
    final time = DateTime.utc(2026, 1, 1);
    final original = await (await repo.createBackup(time)).encode();
    await repo.setBankApp(first, favorites: [first.id, second.id]);
    final bytes = await (await repo.createBackup(time)).encode();
    expect(bytes, orderedEquals(original));

    final target = SqliteSplitRepository(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
    addTearDown(target.close);
    await target.setBankApp(second, favorites: [second.id]);
    await target.restoreBackup(await LedgerBackup.decode(bytes));
    final restored = await target.load();
    expect(restored.groups.single.name, '測試旅行');
    expect(restored.selectedBank, second);
    expect(restored.favorites, [second]);
  });
}
