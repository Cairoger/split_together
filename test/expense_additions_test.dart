import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart' show Sha256;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:split_together/app.dart';
import 'package:split_together/data/ledger_backup.dart';
import 'package:split_together/data/memory_repository.dart';
import 'package:split_together/data/sqlite_repository.dart';
import 'package:split_together/domain.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Finder key(String name) => find.byKey(ValueKey(name));

Future<void> show(WidgetTester t, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    final list = find
        .descendant(
          of: find.byType(ListView).first,
          matching: find.byType(Scrollable),
        )
        .first;
    final position = t.state<ScrollableState>(list).position;
    position.jumpTo(position.minScrollExtent);
    await t.pumpAndSettle();
    await t.scrollUntilVisible(finder, 160, scrollable: list);
  }
  await t.ensureVisible(finder);
  await t.pumpAndSettle();
}

Future<void> tap(WidgetTester t, Finder finder) async {
  await show(t, finder);
  await t.tap(finder);
  await t.pumpAndSettle();
}

Future<void> type(WidgetTester t, Finder finder, String text) async {
  await show(t, finder);
  await t.enterText(finder, text);
  await t.pumpAndSettle();
}

void main() {
  test('共同部分依既有 ID 尾差平分，可全數加點，拒絕超額、無效金額和非參與者', () {
    Map<String, int> split(Map<String, int> extras) =>
        SplitService.divideExpense(100, SplitMethod.equal, [
          'c',
          'b',
          'a',
        ], extras);
    expect(split({'c': 3}), {'a': 33, 'b': 32, 'c': 35});
    expect(split({'a': 30, 'c': 70}), {'a': 30, 'b': 0, 'c': 70});
    for (final extras in [
      {'a': 101},
      {'a': 0},
      {'b': -1},
      {'z': 1},
    ]) {
      expect(() => split(extras), throwsFormatException);
    }
  });

  test('SQLite 重開與格式 4 還原保留兩筆精確加點、分攤及餘額，舊格式拒絕加點', () async {
    sqfliteFfiInit();
    final dir = await Directory.systemTemp.createTemp('split-additions-');
    addTearDown(() => dir.delete(recursive: true));
    SqliteSplitRepository open() => SqliteSplitRepository(
      factory: databaseFactoryFfi,
      path: p.join(dir.path, 'ledger.db'),
    );
    var repo = open();
    addTearDown(() => repo.close());
    final id = await repo.createGroup('聚餐', '聚餐', ['小林', '小安', '小陳']);
    final group = (await repo.load()).groups.single;
    final people = group.members.map((m) => m.id).toList();
    final extras = {people[1]: 20001, people[3]: 99};
    final shares = SplitService.divideExpense(
      120000,
      SplitMethod.equal,
      people,
      extras,
    );
    final now = DateTime.utc(2026, 12);
    await repo.saveExpense(
      id,
      Expense(
        id: 'food',
        title: '晚餐',
        amount: 120000,
        payerId: group.self.id,
        method: SplitMethod.equal,
        category: '餐飲',
        spentAt: now,
        note: '',
        createdAt: now,
        updatedAt: now,
        shares: shares,
        inputs: extras,
      ),
    );
    await repo.close();
    repo = open();
    final saved = (await repo.load()).groups.single;
    expect(saved.expenses.single.inputs, extras);
    expect(saved.expenses.single.shares, shares);
    final bytes = await (await repo.createBackup(now)).encode();
    expect(jsonDecode(utf8.decode(bytes))['version'], 4);
    final restored = MemorySplitRepository();
    await restored.restoreBackup(await LedgerBackup.decode(bytes));
    final copy = (await restored.load()).groups.single;
    expect(copy.expenses.single.inputs, extras);
    expect(copy.expenses.single.shares, shares);
    expect(BalanceService.balances(copy), BalanceService.balances(saved));
    for (final change in <void Function(Map<String, dynamic>)>[
      (doc) => doc['version'] = 3,
      // 改動整輪平分的金額，確保份額一定改變。只加 1 分可能剛好抵銷
      // 該成員原本分到的尾差，導致測試結果取決於隨機產生的成員 ID。
      (doc) => doc['data']['groups'][0]['expenses'][0]['inputs'][people[1]] =
          extras[people[1]]! + people.length,
      (doc) => doc['data']['groups'][0]['expenses'][0]['inputs']['unknown'] = 1,
    ]) {
      final doc = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      change(doc);
      doc.remove('sha256');
      final digest = await Sha256().hash(utf8.encode(jsonEncode(doc)));
      doc['sha256'] = digest.bytes
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join();
      await expectLater(
        LedgerBackup.decode(utf8.encode(jsonEncode(doc))),
        throwsFormatException,
      );
    }
  });

  testWidgets('窄版大字加點、超額防呆、切換草稿、重開與移除後恢復平分', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 540);
    t.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final repo = MemorySplitRepository();
    await repo.createGroup('週末', '聚餐', ['小林', '小安', '小陳']);
    final group = (await repo.load()).groups.single;
    final lin = group.members.firstWhere((m) => m.name == '小林').id;
    final field = key('extra-amount-$lin'), save = key('expense-save');
    await t.pumpWidget(SplitTogetherApp(repository: repo));
    await t.pumpAndSettle();
    await tap(t, find.text('群組'));
    await tap(t, find.text('新增消費'));
    await type(t, key('expense-title'), '午餐');
    await type(t, key('expense-amount'), '1200');
    await tap(t, find.text('新增個人加點'));
    await tap(t, key('add-extra-$lin'));
    await type(t, field, '1220');
    await show(t, find.textContaining(r'個人加點超出帳單 NT$20'));
    await show(t, save);
    expect(t.widget<FilledButton>(save).onPressed, isNull);
    await type(t, field, '200');
    await show(t, find.text(r'扣除加點後，NT$1,000 由 4 人平分'));
    await tap(t, key('expense-method-toggle'));
    await tap(t, key('expense-method-weight'));
    await tap(t, key('expense-method-equal'));
    await tap(t, key('expense-member-$lin'));
    await show(t, find.text(r'每人 NT$400'));
    await tap(t, key('expense-member-$lin'));
    await tap(t, save);
    final saved = (await repo.load()).groups.single.expenses.single;
    expect(saved.payerId, group.self.id);
    expect(saved.inputs, {lin: 20000});
    for (final member in group.members) {
      expect(saved.shares[member.id], member.id == lin ? 45000 : 25000);
    }
    await tap(t, find.text('週末'));
    await tap(t, find.text('午餐'));
    await show(t, find.textContaining(r'含個人加點 NT$200'));
    await tap(t, find.text('編輯消費'));
    await show(t, field);
    expect(t.widget<TextFormField>(field).initialValue, '200');
    await tap(t, find.byTooltip('移除小林的加點'));
    await show(t, find.text(r'每人 NT$300'));
    await tap(t, save);
    final updated = (await repo.load()).groups.single.expenses.single;
    expect(updated.id, saved.id);
    expect(updated.inputs, isEmpty);
    expect(updated.shares.values, everyElement(30000));
    expect(t.takeException(), isNull);
  });
}
