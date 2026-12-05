import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:split_together/data/memory_repository.dart';
import 'package:split_together/data/repository.dart';
import 'package:split_together/data/sqlite_repository.dart';
import 'package:split_together/domain.dart';
import 'package:split_together/screens/settlement_screen.dart';
import 'package:split_together/state.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final day = DateTime.utc(2026, 12, 1);

Future<Ledger> seed(SplitRepository repo) async {
  final id = await repo.createGroup('晚餐', '聚餐', ['小林']);
  final group = (await repo.load()).groups.single;
  await repo.saveExpense(
    id,
    Expense(
      id: 'meal',
      title: '晚餐',
      amount: 60000,
      payerId: group.self.id,
      method: SplitMethod.equal,
      category: '餐飲',
      spentAt: day,
      note: '',
      createdAt: day,
      updatedAt: day,
      shares: {for (final member in group.members) member.id: 30000},
      inputs: const {},
    ),
  );
  return (await repo.load()).groups.single;
}

Repayment payment(
  Ledger group,
  String id,
  int amount, {
  int registered = 1,
  int paid = 1,
}) => Repayment(
  id: id,
  fromId: group.members.singleWhere((m) => !m.isSelf).id,
  toId: group.self.id,
  amount: amount,
  paidAt: day.add(Duration(days: paid)),
  note: '轉帳核對',
  createdAt: day.add(Duration(days: registered)),
);

class _FailOnce extends MemorySplitRepository {
  bool fail = true;
  @override
  Future<void> correctRepayment(
    String groupId,
    Repayment original,
    int amount,
  ) async {
    if (fail) {
      fail = false;
      throw StateError('模擬寫入失敗');
    }
    return super.correctRepayment(groupId, original, amount);
  }
}

void main() {
  sqfliteFfiInit();
  for (final sqlite in [false, true]) {
    test(
      '${sqlite ? 'SQLite' : '記憶體'}依登記時間與穩定 ID 決定最後一筆，拒絕舊表單、超額及封存修改',
      () async {
        final SplitRepository repo = sqlite
            ? SqliteSplitRepository(
                factory: databaseFactoryFfi,
                path: inMemoryDatabasePath,
              )
            : MemorySplitRepository();
        addTearDown(repo.close);
        final group = await seed(repo);
        final first = payment(group, 'old', 5000, paid: 3);
        final tie = payment(group, 'b', 5000, registered: 2, paid: 2);
        final latest = payment(group, 'a', 5000, registered: 2, paid: 1);
        await repo.addRepayment(group.id, first);
        await repo.addRepayment(group.id, tie);
        await repo.addRepayment(group.id, latest);
        final current = (await repo.load()).groups.single;
        expect(current.repayments.first.id, first.id);
        expect(latestRepayment(current)!.id, latest.id);
        expect(repaymentCorrectionLimit(current, latest), 20000);
        for (final invalid in [first, tie]) {
          await expectLater(
            repo.correctRepayment(group.id, invalid, 1000),
            throwsFormatException,
          );
        }
        for (final invalid in [0, -1, 20001]) {
          await expectLater(
            repo.correctRepayment(group.id, latest, invalid),
            throwsFormatException,
          );
        }
        await repo.correctRepayment(group.id, latest, 20000);
        await expectLater(
          repo.correctRepayment(group.id, latest, 1000),
          throwsFormatException,
        );
        final settled = (await repo.load()).groups.single;
        expect(settled.repayments, hasLength(3));
        expect(BalanceService.balances(settled).values, everyElement(0));
        await repo.setArchived(group.id, true);
        await expectLater(
          repo.correctRepayment(group.id, latestRepayment(settled)!, 1000),
          throwsFormatException,
        );
      },
    );
  }

  test('SQLite 同 ID 直接更新，失敗整筆回滾，重開後只變金額並保留日期與備註', () async {
    final directory = await Directory.systemTemp.createTemp('repayment-edit');
    final path = p.join(directory.path, 'ledger.db');
    SqliteSplitRepository open() =>
        SqliteSplitRepository(factory: databaseFactoryFfi, path: path);
    var repo = open();
    addTearDown(() async {
      await repo.close();
      await directory.delete(recursive: true);
    });
    final group = await seed(repo);
    final old = payment(group, 'receipt', 25000, paid: -1);
    await repo.addRepayment(group.id, old);
    final before = (await repo.load()).groups.single;
    expect(BalanceService.balances(before)[group.self.id], 5000);
    final db = await databaseFactoryFfi.openDatabase(path);
    await db.execute(
      "CREATE TRIGGER no_delete BEFORE DELETE ON settlements BEGIN SELECT RAISE(ABORT, '不可刪除'); END",
    );
    await db.execute(
      "CREATE TRIGGER no_insert BEFORE INSERT ON settlements BEGIN SELECT RAISE(ABORT, '不可另建'); END",
    );
    await db.execute(
      "CREATE TRIGGER fail_write AFTER UPDATE ON settlements BEGIN SELECT RAISE(ABORT, '模擬寫入失敗'); END",
    );
    await expectLater(
      repo.correctRepayment(group.id, old, 20000),
      throwsA(isA<DatabaseException>()),
    );
    final failed = (await repo.load()).groups.single;
    expect(failed.updatedAt, before.updatedAt);
    expect(failed.repayments.single.amount, 25000);
    await db.execute('DROP TRIGGER fail_write');
    await repo.correctRepayment(group.id, old, 20000);
    await repo.close();
    repo = open();
    final after = (await repo.load()).groups.single;
    final corrected = after.repayments.single;
    expect(corrected.id, old.id);
    expect(corrected.amount, 20000);
    expect(corrected.fromId, old.fromId);
    expect(corrected.toId, old.toId);
    expect(corrected.paidAt, old.paidAt);
    expect(corrected.createdAt, old.createdAt);
    expect(corrected.note, old.note);
    expect(BalanceService.balances(after)[group.self.id], 10000);
    expect(after.expenseByCategory, before.expenseByCategory);
  });

  testWidgets('窄螢幕大字更正最後一筆，取消或寫入失敗保留原款，重試更新餘額', (t) async {
    final repo = _FailOnce();
    final group = await seed(repo);
    await repo.addRepayment(group.id, payment(group, 'receipt', 25000));
    final controller = AppController(repo);
    await controller.initialize();
    t.view.physicalSize = const Size(320, 540);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpWidget(
      AppScope(
        controller: controller,
        child: MaterialApp(
          theme: ThemeData.dark(),
          home: SettlementScreen(groupId: group.id),
        ),
      ),
    );
    await t.pumpAndSettle();
    Future<void> tap(String text) async {
      final target = find.text(text);
      if (target.evaluate().isEmpty) {
        await t.scrollUntilVisible(
          target,
          200,
          scrollable: find.byType(Scrollable).first,
        );
      }
      await t.ensureVisible(target);
      await t.pumpAndSettle();
      await t.tap(target);
      await t.pumpAndSettle();
    }

    const edit = '更正最後一筆還款金額';
    await tap(edit);
    expect(find.text('250'), findsOneWidget);
    expect(find.text(r'上限 NT$300'), findsOneWidget);
    await t.enterText(find.byType(TextField), '200');
    await tap('取消');
    expect((await repo.load()).groups.single.repayments.single.amount, 25000);
    await tap(edit);
    await t.enterText(find.byType(TextField), '301');
    await t.pumpAndSettle();
    expect(
      t
          .widget<FilledButton>(find.widgetWithText(FilledButton, '確認更正'))
          .onPressed,
      isNull,
    );
    await t.enterText(find.byType(TextField), '200');
    await tap('確認更正');
    expect(find.textContaining('原紀錄已保留'), findsOneWidget);
    expect(find.text('200'), findsOneWidget);
    expect((await repo.load()).groups.single.repayments.single.amount, 25000);
    await tap('確認更正');
    expect((await repo.load()).groups.single.repayments.single.amount, 20000);
    expect(find.text(r'小林 → 你｜NT$100'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
