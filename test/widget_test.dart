import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:split_together/app.dart';
import 'package:split_together/data/ledger_backup.dart';
import 'package:split_together/data/memory_repository.dart';
import 'package:split_together/domain.dart';

Finder _field(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

Future<void> _reveal(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    final list = find.byType(ListView).first;
    final scrollable = find
        .descendant(of: list, matching: find.byType(Scrollable))
        .first;
    final position = tester.state<ScrollableState>(scrollable).position;
    position.jumpTo(position.minScrollExtent);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(finder, 240, scrollable: scrollable);
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await _reveal(tester, finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _tapText(WidgetTester tester, String label) =>
    _tap(tester, find.text(label));

Future<void> _enter(WidgetTester tester, String label, String text) async {
  final field = _field(label);
  await _reveal(tester, field);
  await tester.enterText(field, text);
  await tester.pumpAndSettle();
}

Future<void> _launch(
  WidgetTester tester,
  MemorySplitRepository repo, {
  Size size = const Size(480, 850),
  double scale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(SplitTogetherApp(repository: repo));
  await tester.pumpAndSettle();
}

Future<void> _back(WidgetTester tester) async {
  await tester.tap(find.byType(BackButton));
  await tester.pumpAndSettle();
}

Future<void> _owe(
  MemorySplitRepository repo,
  String from,
  String to,
  int amount,
) async {
  final g = (await repo.load()).groups.single;
  String id(String name) => g.members.singleWhere((m) => m.name == name).id;
  final date = DateTime.utc(2026, 12, 2);
  await repo.saveExpense(
    g.id,
    Expense(
      id: 'e${g.expenses.length}',
      title: '餐費${g.expenses.length}',
      amount: amount,
      payerId: id(to),
      method: SplitMethod.equal,
      category: '餐飲',
      spentAt: date,
      note: '',
      createdAt: date,
      updatedAt: date,
      shares: {id(from): amount},
      inputs: const {},
    ),
  );
}

Future<void> _record(
  WidgetTester tester,
  String from,
  String to,
  String amount,
  String remaining,
) async {
  final payer = from == '我' ? '你' : from;
  final payee = to == '我' ? '你' : to;
  final row = find.ancestor(
    of: find.textContaining('$payer → $payee｜'),
    matching: find.byType(Card),
  );
  await _tap(tester, find.descendant(of: row, matching: find.text('登記已付款')));
  await _enter(tester, '還款金額', amount);
  final paid = '這次實付 NT\$$amount';
  final after = '記錄後，$from在群組仍應付 NT\$$remaining';
  expect(find.text(paid), findsOneWidget);
  expect(find.text(after), findsOneWidget);
  await _tapText(tester, '儲存還款');
  final confirmation = find.descendant(
    of: find.byType(AlertDialog),
    matching: find.textContaining(paid),
  );
  expect(tester.widget<Text>(confirmation).data, contains(after));
  await _tapText(tester, '確認記錄');
  await _reveal(tester, find.text('已記錄實付 · $from → $to NT\$$amount'));
}

void main() {
  testWidgets('分類僅篩明細，總額、比例和全組還款不變', (t) async {
    final repo = MemorySplitRepository();
    await repo.createGroup('週末', '旅遊', ['小林', '小安']);
    await _owe(repo, '小林', '小安', 90000);
    final g = (await repo.load()).groups.single;
    final lin = g.members.singleWhere((m) => m.name == '小林');
    final day = DateTime(2025);
    await repo.saveExpense(
      g.id,
      Expense(
        id: 'bus',
        title: '公車',
        amount: 30000,
        payerId: lin.id,
        method: SplitMethod.equal,
        category: '交通',
        spentAt: day,
        note: '不放進還款清單',
        createdAt: day,
        updatedAt: day,
        shares: {g.self.id: 30000},
        inputs: const {},
      ),
    );
    await _launch(t, repo);
    await _tapText(t, '群組');
    await _tapText(t, '週末');
    await _tapText(t, '只看餐飲');
    expect(find.text('餐費0'), findsOneWidget);
    expect(find.text('公車'), findsNothing);
    await _reveal(t, find.text(r'NT$1,200'));
    await _reveal(t, find.text('75%'));
    expect(find.text('25%'), findsOneWidget);
    await _tapText(t, '全部分類');
    await _reveal(t, find.text('公車'));
    await _tapText(t, '只看餐飲');
    await _tapText(t, '查看還款建議');
    final mine = find.text(r'你 → 小安｜NT$300');
    final other = find.text(r'小林 → 小安｜NT$600');
    await _reveal(t, other);
    expect(t.getTopLeft(mine).dy, lessThan(t.getTopLeft(other).dy));
    await _reveal(t, find.text('我的轉帳'));
    await _reveal(t, find.text('其他成員'));
    await _tapText(t, '複製還款清單');
    expect(
      find.text('週末｜建議還款清單\n小林 → 小安　NT\$600\n我 → 小安　NT\$300'),
      findsOneWidget,
    );
    await _tapText(t, '取消');
    await _back(t);
    expect(find.text('公車'), findsNothing);
  });

  testWidgets('淨額為零仍分列應收付，含舊封存群組且可預覽複製，不開放寫入', (t) async {
    final old = MemorySplitRepository();
    const name = '週末一起旅行用很長暱稱的小林';
    await old.createGroup('舊帳', '聚餐', [name]);
    await _owe(old, name, '我', 30000);
    final g = (await old.load()).groups.single;
    final archived = Ledger(
      id: g.id,
      name: g.name,
      category: g.category,
      archived: true,
      createdAt: g.createdAt,
      updatedAt: g.updatedAt,
      members: g.members,
      expenses: g.expenses,
      repayments: g.repayments,
    );
    final repo = MemorySplitRepository();
    await repo.restoreBackup(
      LedgerBackup.fromData(
        AppData(defaultName: '我', groups: [archived]),
        DateTime.now(),
      ),
    );
    final id = await repo.createGroup('新帳', '聚餐', ['小安']);
    final active = (await repo.load()).groups.singleWhere(
      (item) => item.id == id,
    );
    final other = active.members.singleWhere((m) => !m.isSelf);
    final day = DateTime(2025);
    await repo.saveExpense(
      id,
      Expense(
        id: 'new',
        title: '晚餐',
        amount: 30000,
        payerId: other.id,
        method: SplitMethod.equal,
        category: '餐飲',
        spentAt: day,
        note: '',
        createdAt: day,
        updatedAt: day,
        shares: {active.self.id: 30000},
        inputs: const {},
      ),
    );
    await _launch(t, repo, size: const Size(320, 540), scale: 1.6);
    await _tapText(t, '群組');
    await _reveal(t, find.text('我的淨餘額'));
    expect(find.text(r'NT$300'), findsNWidgets(2));
    for (final label in ['總應收', '總應付']) {
      expect(
        t.getTopLeft(find.text(label)).dy,
        lessThan(t.getTopLeft(find.text('我的淨餘額')).dy),
      );
    }
    expect(find.text(r'NT$0'), findsOneWidget);
    expect(find.textContaining('不會互相抵銷'), findsOneWidget);
    await _tapText(t, '已封存');
    await _tapText(t, '舊帳');
    await _tapText(t, '建議怎麼轉帳');
    await _reveal(t, find.text('$name → 你｜NT\$300'));
    expect(find.text('登記已付款'), findsNothing);
    final messenger = t.binding.defaultBinaryMessenger;
    String? copied;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    const text = '舊帳｜建議還款清單\n$name → 我　NT\$300';
    await _tapText(t, '複製還款清單');
    expect(find.text(text), findsOneWidget);
    expect(copied, isNull);
    await _tapText(t, '確認複製');
    expect(copied, text);
    expect(t.takeException(), isNull);
  });

  testWidgets('實付 100 後只複製待還 200，取消不動剪貼簿，刪除紀錄後恢復 300', (t) async {
    final repo = MemorySplitRepository();
    await repo.setDefaultName('小宇');
    await repo.createGroup('週五', '聚餐', ['小林']);
    await _owe(repo, '小宇', '小林', 30000);
    await _launch(t, repo);
    await _tapText(t, '群組');
    await _tapText(t, '週五');
    await _tapText(t, '查看還款建議');
    await _tapText(t, '登記已付款');
    await _tap(t, find.textContaining('實際付款日　'));
    final picker = t.widget<CalendarDatePicker>(
      find.byType(CalendarDatePicker),
    );
    expect(shortDate(picker.lastDate), shortDate(DateTime.now()));
    await _tapText(t, '取消');
    await _enter(t, '還款金額', '100');
    await _enter(t, '備註（選填）', '私下備註');
    await _tapText(t, '儲存還款');
    await _tapText(t, '確認記錄');
    final messenger = t.binding.defaultBinaryMessenger;
    final copied = <String>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    const text = '週五｜建議還款清單\n小宇 → 小林　NT\$200';
    await _tapText(t, '複製還款清單');
    expect(find.text(text), findsOneWidget);
    await _tapText(t, '取消');
    expect(copied, isEmpty);
    await _tapText(t, '複製還款清單');
    await _tapText(t, '確認複製');
    expect(copied, [text]);
    await _tapText(t, '刪除這筆紀錄');
    expect(find.textContaining('小宇 → 小林　NT\$100'), findsOneWidget);
    await _tapText(t, '取消');
    await _reveal(t, find.text(r'你 → 小林｜NT$200'));
    await _tapText(t, '刪除這筆紀錄');
    await _tapText(t, '確認刪除');
    await _reveal(t, find.text(r'你 → 小林｜NT$300'));
    expect((await repo.load()).groups.single.repayments, isEmpty);
    expect(copied, [text]);
  });

  testWidgets('刪除前預覽從應收轉為應付，取消保留原帳，確認保留已還款', (t) async {
    final repo = MemorySplitRepository();
    await repo.createGroup('午餐帳本', '聚餐', ['小林']);
    final g = (await repo.load()).groups.single;
    final me = g.self.id, lin = g.members.singleWhere((m) => !m.isSelf).id;
    final date = DateTime.utc(2026, 12, 1);
    await repo.saveExpense(
      g.id,
      Expense(
        id: 'dinner',
        title: '雙人套餐',
        amount: 60000,
        payerId: me,
        method: SplitMethod.equal,
        category: '餐飲',
        spentAt: date,
        note: '',
        createdAt: date,
        updatedAt: date,
        shares: {me: 30000, lin: 30000},
        inputs: const {},
      ),
    );
    await repo.addRepayment(
      g.id,
      Repayment(
        id: 'paid',
        fromId: lin,
        toId: me,
        amount: 20000,
        paidAt: date,
        note: '',
        createdAt: date,
      ),
    );
    await _launch(t, repo, size: const Size(320, 540), scale: 1.6);
    await _tapText(t, '群組');
    await _tapText(t, '午餐帳本');
    await _tapText(t, '雙人套餐');
    await _tapText(t, '刪除消費');
    expect(find.textContaining(r'你　應收 NT$100 → 應付 NT$200'), findsOneWidget);
    expect(find.textContaining('不會實際退款'), findsOneWidget);
    await _tapText(t, '取消');
    final unchanged = (await repo.load()).groups.single;
    expect(unchanged.expenses, hasLength(1));
    expect(BalanceService.balances(unchanged)[me], 10000);
    await _tapText(t, '刪除消費');
    await _tapText(t, '刪除');
    final saved = (await repo.load()).groups.single;
    expect(saved.expenses, isEmpty);
    expect(saved.repayments.single.id, 'paid');
    expect(BalanceService.balances(saved)[me], -20000);
    expect(t.takeException(), isNull);
  });
  testWidgets('展開建議只說明實際餘額與獨立範例，確認實付後才重算', (tester) async {
    final repo = MemorySplitRepository();
    await repo.createGroup('接力', '聚餐', ['小林', '小安']);
    await _owe(repo, '我', '小林', 30000);
    await _owe(repo, '小林', '小安', 30000);
    await repo.setAppearance(AppAppearance.dark);
    await _launch(tester, repo, size: const Size(320, 540), scale: 1.6);
    await _tapText(tester, '群組');
    await _tapText(tester, '接力');
    await _tapText(tester, '查看還款建議');
    expect(find.text('這是轉帳建議，還沒付款'), findsOneWidget);
    expect(find.text(r'你 → 小安｜NT$300'), findsOneWidget);
    expect(find.text('範例'), findsNothing);
    await _tapText(tester, '為什麼這樣轉？');
    await _reveal(tester, find.text('範例'));
    expect(find.textContaining('收款人可能不同'), findsOneWidget);
    expect(find.textContaining('小林就不用先收再轉'), findsOneWidget);
    expect(find.text('記錄還款'), findsNothing);
    await _tapText(tester, '我（你）');
    await _reveal(tester, find.text('0 − 300 ＋ 0 − 0 ＝ -300（元）'));
    expect(find.text(r'自己分攤　NT$300'), findsOneWidget);
    final before = (await repo.load()).groups.single;
    expect(before.repayments, isEmpty);
    expect(BalanceService.balances(before)[before.self.id], -30000);
    await _tapText(tester, '登記已付款');
    await _enter(tester, '還款金額', '100');
    await _tapText(tester, '儲存還款');
    expect((await repo.load()).groups.single.repayments, isEmpty);
    await _tapText(tester, '確認記錄');
    await _reveal(tester, find.text(r'你 → 小安｜NT$200'));
    expect((await repo.load()).groups.single.repayments.single.amount, 10000);
    expect(tester.takeException(), isNull);
  });

  testWidgets('部分還款重新分配給不同對象，撤銷後恢復原餘額，消費分類不變', (tester) async {
    final repo = MemorySplitRepository();
    await repo.createGroup('四人', '聚餐', ['小林', '小安', '小晴']);
    await _owe(repo, '我', '小林', 30000);
    await _owe(repo, '小晴', '小林', 10000);
    await _owe(repo, '小晴', '小安', 15000);
    final before = (await repo.load()).groups.single;
    expect(before.expenseByCategory, {'餐飲': 55000});
    await _launch(tester, repo);
    await _tapText(tester, '群組');
    await _tapText(tester, '四人');
    await _tapText(tester, '查看還款建議');
    await _record(tester, '我', '小林', '100', '200');
    expect(find.text('更新後的還款建議'), findsOneWidget);
    for (final (name, amount) in [('小林', '50'), ('小安', '150')]) {
      await _reveal(tester, find.text('你 → $name｜NT\$$amount'));
    }
    final after = (await repo.load()).groups.single;
    expect(after.repayments.single.amount, 10000);
    expect(after.expenseByCategory, before.expenseByCategory);
    expect(BalanceService.balances(after)[after.self.id], -20000);
    await _reveal(tester, find.textContaining(r'實付 NT$100　·'));
    await _tapText(tester, '刪除這筆紀錄');
    expect(find.textContaining('不會撤回已完成的銀行轉帳或現金付款'), findsOneWidget);
    await _tapText(tester, '取消');
    expect((await repo.load()).groups.single.repayments.single.amount, 10000);
    await _tapText(tester, '刪除這筆紀錄');
    await _tapText(tester, '確認刪除');
    final restored = (await repo.load()).groups.single;
    expect(restored.repayments, isEmpty);
    expect(restored.expenseByCategory, before.expenseByCategory);
    expect(BalanceService.balances(restored), BalanceService.balances(before));
    await _reveal(tester, find.text(r'你 → 小林｜NT$300'));
    expect(find.text('更新後的還款建議'), findsNothing);
  });

  testWidgets('本人歸零但朋友尚欠款時不能封存，全組結清後可封存並找回兩筆還款', (tester) async {
    final repo = MemorySplitRepository();
    final id = await repo.createGroup('旅伴', '聚餐', ['小林', '小安']);
    await _owe(repo, '小安', '小林', 30000);
    await repo.setAppearance(AppAppearance.dark);
    await _launch(tester, repo, size: const Size(320, 540), scale: 1.6);
    await _tapText(tester, '群組');
    await _tapText(tester, '旅伴');
    for (final (amount, remaining) in [('100', '200'), ('200', '0')]) {
      await _reveal(tester, find.text(r'我的餘額 · NT$0'));
      expect(find.textContaining('全組尚未結清'), findsOneWidget);
      await _tap(tester, find.byTooltip('群組選項'));
      expect(find.text('封存群組'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await expectLater(repo.setArchived(id, true), throwsFormatException);
      await _tapText(tester, '查看還款建議');
      await _reveal(tester, find.text('你已結清，其他成員仍有款項待還。'));
      expect(find.text('所有帳目已結清'), findsNothing);
      await _record(tester, '小安', '小林', amount, remaining);
      if (remaining == '200') {
        await _reveal(tester, find.text(r'小安 → 小林｜NT$200'));
      } else {
        await _reveal(tester, find.text('所有帳目已結清'));
        expect(find.text('複製還款清單'), findsNothing);
      }
      await _back(tester);
    }
    await _reveal(tester, find.text('全組已結清'));
    await _tap(tester, find.byTooltip('群組選項'));
    await _tapText(tester, '封存群組');
    await _tapText(tester, '封存');
    await _reveal(tester, find.textContaining('群組 → 已封存'));
    await _back(tester);
    await _tapText(tester, '已封存');
    await _tapText(tester, '旅伴');
    for (final archived in [true, false]) {
      final g = (await repo.load()).groups.single;
      expect(g.archived, archived);
      expect(g.expenses.single.amount, 30000);
      expect(
        g.repayments.map((r) => r.amount),
        unorderedEquals([10000, 20000]),
      );
      expect(g.expenseByCategory, {'餐飲': 30000});
      await _reveal(tester, find.text('分類統計'));
      await _reveal(tester, find.text('100%'));
      await _tapText(tester, '建議怎麼轉帳');
      for (final amount in ['100', '200']) {
        await _reveal(tester, find.textContaining('實付 NT\$$amount　·'));
      }
      await _back(tester);
      if (archived) {
        await _tap(tester, find.byTooltip('群組選項'));
        await _tapText(tester, '解除封存群組');
        await _tapText(tester, '解除封存');
      }
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('四個分頁預設聚餐，空帳本也有完整紀錄，切頁保留群組篩選和捲動', (tester) async {
    final repo = MemorySplitRepository();
    for (var i = 0; i < 12; i++) {
      final id = await repo.createGroup('舊群組 $i', '其他', []);
      await repo.setArchived(id, true);
    }
    await _launch(tester, repo, size: const Size(320, 540), scale: 1.6);
    final nav = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(nav.selectedIndex, 0);
    expect(nav.destinations.cast<NavigationDestination>().map((d) => d.label), [
      '聚餐',
      '群組',
      '我的支出',
      '設定',
    ]);
    expect(find.text('開始聚餐分帳'), findsOneWidget);
    expect(find.text('新增消費'), findsNothing);
    expect(find.text('搜尋朋友或金額'), findsNothing);
    await _tapText(tester, '全部聚餐紀錄');
    await _back(tester);
    await _tapText(tester, '群組');
    await _tapText(tester, '已封存');
    await _reveal(tester, find.text('舊群組 5'));
    final scrollable = find
        .descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        )
        .first;
    double offset() =>
        tester.state<ScrollableState>(scrollable).position.pixels;
    final before = offset();
    expect(before, greaterThan(0));
    await _tapText(tester, '設定');
    await _tapText(tester, '聚餐');
    await _tapText(tester, '群組');
    expect(offset(), closeTo(before, 1));
    expect(find.text('舊群組 5'), findsOneWidget);
    await _reveal(tester, find.text('已封存'));
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '已封存'))
          .selected,
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  Future<void> addCategory(
    MemorySplitRepository repo,
    Ledger group,
    String category,
    int amount,
  ) async {
    final now = DateTime.now();
    await repo.saveExpense(
      group.id,
      Expense(
        id: category,
        title: '測試消費',
        amount: amount,
        payerId: group.self.id,
        method: SplitMethod.equal,
        category: category,
        spentAt: now,
        note: '',
        createdAt: now,
        updatedAt: now,
        shares: {group.members.firstWhere((m) => !m.isSelf).id: amount},
        inputs: {},
      ),
    );
  }

  testWidgets('統計與群組明細依金額排列，還款與聚餐記帳不影響比例', (tester) async {
    final repo = MemorySplitRepository();
    await repo.createGroup('週末郊遊', '旅遊', ['小安']);
    final group = (await repo.load()).groups.single;
    await addCategory(repo, group, '交通', 40000);
    await addCategory(repo, group, '餐飲', 60000);

    void checkBars() {
      expect(
        tester.getTopLeft(find.text('餐飲')).dy,
        lessThan(tester.getTopLeft(find.text('交通')).dy),
      );
      for (final (name, amount, percentage, ratio) in [
        ('餐飲', r'NT$600', '60%', 0.6),
        ('交通', r'NT$400', '40%', 0.4),
      ]) {
        final row = find.widgetWithText(ListTile, name);
        expect(
          find.descendant(of: row, matching: find.text(amount)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: row, matching: find.text(percentage)),
          findsOneWidget,
        );
        final bar = find.descendant(
          of: row,
          matching: find.byType(FractionallySizedBox),
        );
        expect(tester.widget<FractionallySizedBox>(bar).widthFactor, ratio);
      }
    }

    await _launch(tester, repo);
    await _tapText(tester, '群組');
    await _tapText(tester, '跨群組統計');
    await _tapText(tester, '週末郊遊');
    checkBars();
    await tester.pumpWidget(const SizedBox.shrink());

    final now = DateTime.now();
    await repo.addRepayment(
      group.id,
      Repayment(
        id: 'repayment',
        fromId: group.members.firstWhere((m) => !m.isSelf).id,
        toId: group.self.id,
        amount: 10000,
        paidAt: now,
        note: '',
        createdAt: now,
      ),
    );
    await repo.saveQuickMeal(
      QuickMeal(
        id: 'meal',
        createdAt: now,
        total: 219600,
        payerId: quickMealSelfId,
        people: {
          quickMealSelfId: '我',
          for (var i = 1; i <= 3; i++) quickMealGuestId('meal', i): '朋友$i',
        },
      ),
    );
    await repo.setQuickMealPersonalExpense('meal', true);
    expect((await repo.load()).personalExpenses(now).monthTotal, 54900);

    await _launch(tester, repo);
    await _tapText(tester, '群組');
    await _tapText(tester, '跨群組統計');
    expect(find.text(r'群組總消費 · NT$1,000'), findsOneWidget);
    await _tapText(tester, '週末郊遊');
    checkBars();
    await _back(tester);
    await _tapText(tester, '週末郊遊');
    await _reveal(tester, find.text('分類統計'));
    checkBars();
  });

  testWidgets('深色窄螢幕大字可讀取長分類、完整金額與比例，空群組顯示提示', (tester) async {
    final repo = MemorySplitRepository();
    await repo.setAppearance(AppAppearance.dark);
    await repo.createGroup('旅費', '旅遊', ['小安']);
    final group = (await repo.load()).groups.single;
    const name = '跨縣市旅行期間的長途交通與住宿共同支出';
    await addCategory(repo, group, name, Money.maxMinor);
    await repo.createGroup('空群組', '其他', ['小安']);
    await _launch(tester, repo, size: const Size(320, 540), scale: 1.6);
    await _tapText(tester, '群組');
    await _tapText(tester, '跨群組統計');
    await _tapText(tester, '空群組');
    expect(find.text('尚無消費紀錄'), findsOneWidget);
    await _tapText(tester, '旅費');
    await _reveal(tester, find.text(name));
    for (final label in [name, r'NT$99,999,999.99']) {
      final paragraph = tester.renderObject<RenderParagraph>(find.text(label));
      expect(paragraph.didExceedMaxLines, isFalse);
    }
    expect(find.text('100%'), findsOneWidget);
    expect(
      find.bySemanticsLabel('$name，NT\$99,999,999.99，佔100%'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('T01/T11 create, rename a member, archive and reopen a group', (
    tester,
  ) async {
    final repo = MemorySplitRepository();
    await _launch(tester, repo);
    expect(find.text('開始聚餐分帳'), findsOneWidget);
    await _tapText(tester, '群組');
    await _tapText(tester, '建立群組');
    await _tapText(tester, '儲存群組');
    expect(find.text('請輸入群組名稱'), findsOneWidget);
    expect((await repo.load()).groups, isEmpty);
    await _enter(tester, '群組名稱', '台南小旅行');
    await _enter(tester, '其他成員（選填）', '小安');
    await _tapText(tester, '儲存群組');
    expect(find.text('尚無消費紀錄'), findsOneWidget);
    await _tapText(tester, '成員管理');
    expect(find.text('我'), findsOneWidget);
    await _tap(tester, find.byTooltip('小安的成員選項'));
    await _tapText(tester, '重新命名');
    await _enter(tester, '名稱', '小晴');
    await _tapText(tester, '儲存');
    expect(find.text('小晴'), findsOneWidget);
    await _back(tester);
    await _tap(tester, find.byTooltip('群組選項'));
    await _tapText(tester, '封存群組');
    await _tapText(tester, '封存');
    expect((await repo.load()).groups.single.archived, isTrue);
    expect(find.text('新增消費'), findsNothing);
    await _back(tester);
    expect(find.text('還沒有群組'), findsOneWidget);
    await _tapText(tester, '已封存');
    await _tapText(tester, '台南小旅行');
    await _tap(tester, find.byTooltip('群組選項'));
    await _tapText(tester, '解除封存群組');
    await _tapText(tester, '解除封存');
    expect(find.text('新增消費'), findsOneWidget);
    final group = (await repo.load()).groups.single;
    expect(group.archived, isFalse);
    expect(group.members.where((member) => member.isSelf), hasLength(1));
    expect(group.members.map((member) => member.name), contains('小晴'));
  });

  testWidgets(
    'T05/T07/T08/T11 edit expense, confirm partial repayment and delete expense',
    (tester) async {
      final repo = MemorySplitRepository();
      await repo.createGroup('週末聚餐', '聚餐', ['小安']);
      await _launch(tester, repo);
      await _tapText(tester, '群組');
      await _tapText(tester, '新增消費');
      await _enter(tester, '項目名稱', '晚餐');
      await _enter(tester, '消費金額', '120.005');
      final save = find.widgetWithText(FilledButton, '儲存消費');
      await _reveal(tester, save);
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      await _enter(tester, '消費金額', '120');
      await _tapText(tester, '變更方式');
      await _tapText(tester, '指定金額');
      await _enter(tester, '我的分攤金額', '70');
      await _enter(tester, '小安的分攤金額', '49.99');
      await _reveal(tester, save);
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      expect(find.textContaining(r'NT$0.01'), findsOneWidget);
      await _enter(tester, '小安的分攤金額', '50');
      await _tapText(tester, '儲存消費');
      expect(find.text(r'+NT$50'), findsOneWidget);

      await _tapText(tester, '週末聚餐');
      await _tapText(tester, '晚餐');
      await _tapText(tester, '編輯消費');
      await _enter(tester, '消費金額', '140');
      await _enter(tester, '小安的分攤金額', '70');
      await _tapText(tester, '儲存消費');
      expect(find.text(r'NT$140'), findsOneWidget);
      await _back(tester);
      await _tapText(tester, '查看還款建議');
      await _tapText(tester, '登記已付款');
      await _enter(tester, '還款金額', '70.01');
      final record = find.widgetWithText(FilledButton, '儲存還款');
      expect(tester.widget<FilledButton>(record).onPressed, isNull);
      await _enter(tester, '還款金額', '20');
      await _tapText(tester, '儲存還款');
      expect((await repo.load()).groups.single.repayments, isEmpty);
      await _tapText(tester, '確認記錄');
      expect(find.text(r'小安 → 你｜NT$50'), findsOneWidget);
      await _back(tester);

      await _tapText(tester, '晚餐');
      await _tapText(tester, '刪除消費');
      expect(find.textContaining('既有還款紀錄會保留'), findsOneWidget);
      await _tapText(tester, '取消');
      expect((await repo.load()).groups.single.expenses, hasLength(1));
      await _tapText(tester, '刪除消費');
      await _tapText(tester, '刪除');
      expect(find.text('尚無消費紀錄'), findsOneWidget);
      final group = (await repo.load()).groups.single;
      expect(group.expenses, isEmpty);
      expect(group.repayments.single.amount, 2000);
      await _back(tester);
      expect(find.text(r'−NT$20'), findsOneWidget);
    },
  );

  testWidgets(
    'F11/F12 category totals exclude repayments and clipboard reflects remaining debt',
    (tester) async {
      final repo = MemorySplitRepository();
      final groupId = await repo.createGroup('郊遊', '旅遊', ['小安']);
      final group = (await repo.load()).groups.single;
      final friend = group.members.singleWhere((member) => !member.isSelf);
      final day = DateTime.utc(2026, 3, 4);
      for (final (title, category, amount) in [
        ('午餐', '餐飲', 12125),
        ('點心', '餐飲', 5875),
        ('車票', '交通', 5000),
      ]) {
        await repo.saveExpense(
          groupId,
          Expense(
            id: title,
            title: title,
            amount: amount,
            payerId: group.self.id,
            method: SplitMethod.equal,
            category: category,
            spentAt: day,
            note: '',
            createdAt: day,
            updatedAt: day,
            shares: {friend.id: amount},
            inputs: {},
          ),
        );
      }
      await repo.addRepayment(
        groupId,
        Repayment(
          id: 'p1',
          fromId: friend.id,
          toId: group.self.id,
          amount: 1250,
          paidAt: day,
          note: '',
          createdAt: day,
        ),
      );

      await _launch(tester, repo);
      await _tapText(tester, '群組');
      await _tapText(tester, '跨群組統計');
      expect(find.text('各群組消費'), findsOneWidget);
      expect(find.text(r'群組總消費 · NT$230'), findsOneWidget);
      await _tapText(tester, '郊遊');
      for (final (category, total) in [('餐飲', r'NT$180'), ('交通', r'NT$50')]) {
        final tile = find.widgetWithText(ListTile, category);
        expect(
          find.descendant(of: tile, matching: find.text(total)),
          findsOneWidget,
        );
      }

      await _back(tester);
      await _tapText(tester, '郊遊');
      await _tapText(tester, '查看還款建議');
      final messenger = tester.binding.defaultBinaryMessenger;
      String? clipboard;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard = (call.arguments as Map)['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await _tapText(tester, '複製還款清單');
      await _tapText(tester, '確認複製');
      expect(clipboard, '郊遊｜建議還款清單\n小安 → 我　NT\$217.50');
    },
  );

  testWidgets('T11 failed writes preserve inputs and allow retry', (
    tester,
  ) async {
    final repo = _FailOnceRepository();
    await repo.createGroup('室友', '生活', ['小安']);
    await _launch(tester, repo);
    await _tapText(tester, '群組');
    await _tapText(tester, '新增消費');
    await _enter(tester, '項目名稱', '晚餐');
    await _enter(tester, '消費金額', '83.25');
    await _tapText(tester, '儲存消費');
    expect(find.text('空間不足，請再試一次'), findsOneWidget);
    expect((await repo.load()).groups.single.expenses, isEmpty);
    await _tapText(tester, '儲存消費');
    final saved = (await repo.load()).groups.single.expenses.single;
    expect(saved.title, '晚餐');
    expect(saved.amount, 8325);
  });

  testWidgets('narrow phone with large text can reach forms and settings', (
    tester,
  ) async {
    final repo = MemorySplitRepository();
    await _launch(tester, repo, size: const Size(320, 640), scale: 1.6);
    await _tapText(tester, '群組');
    await _tapText(tester, '建立群組');
    await _enter(tester, '群組名稱', '旅伴');
    await _tapText(tester, '儲存群組');
    await _tapText(tester, '建議怎麼轉帳');
    expect(find.text('所有帳目已結清'), findsOneWidget);
    await _back(tester);
    await _back(tester);
    await _tapText(tester, '設定');
    await _tapText(tester, '我的預設名稱');
    await _enter(tester, '名稱', '小禾');
    await _tapText(tester, '儲存');
    expect((await repo.load()).defaultName, '小禾');
    await _reveal(tester, find.text('本機離線儲存'));
    expect(find.text('本機離線儲存'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _FailOnceRepository extends MemorySplitRepository {
  bool fail = true;

  @override
  Future<void> saveExpense(String groupId, Expense expense) async {
    if (fail) {
      fail = false;
      throw const FormatException('空間不足，請再試一次');
    }
    await super.saveExpense(groupId, expense);
  }
}
