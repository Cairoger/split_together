import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:split_together/app_theme.dart';
import 'package:split_together/data/memory_repository.dart';
import 'package:split_together/domain.dart';
import 'package:split_together/screens/quick_meal_result_screen.dart';
import 'package:split_together/state.dart';

Future<void> showPage(
  WidgetTester tester,
  MemorySplitRepository repo,
  Widget page, {
  ThemeData? theme,
}) async {
  final controller = AppController(repo);
  await controller.initialize();
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    AppScope(
      controller: controller,
      child: MaterialApp(theme: theme, home: page),
    ),
  );
  await tester.pumpAndSettle();
}

QuickMeal meal(String payer, Map<String, String> people, int total) =>
    QuickMeal(
      id: 'meal',
      createdAt: DateTime.utc(2026),
      total: total,
      payerId: payer,
      people: people,
    );

// 呈現層也接受同時有兩種方向的轉帳清單，測試不需改動既有的結算建議。
class _MealWithBothDirections extends QuickMeal {
  _MealWithBothDirections()
    : super.recorded(
        id: 'two-directions',
        createdAt: DateTime.utc(2026),
        total: 120000,
        people: const {quickMealSelfId: '我', 'a': '阿明', 'b': '小美', 'c': '小林'},
        shares: const {
          quickMealSelfId: 30000,
          'a': 30000,
          'b': 30000,
          'c': 30000,
        },
        payments: const {
          quickMealSelfId: 30000,
          'a': 40000,
          'b': 40000,
          'c': 10000,
        },
      );

  @override
  List<Transfer> get transfers => const [
    Transfer(fromId: 'c', toId: quickMealSelfId, amount: 20000),
    Transfer(fromId: quickMealSelfId, toId: 'a', amount: 10000),
    Transfer(fromId: quickMealSelfId, toId: 'b', amount: 10000),
  ];
}

class _AccountReadRepository extends MemorySplitRepository {
  final reads = <String>[];
  bool fail = true;
  @override
  Future<String?> readFriendAccount(String friendId) async {
    reads.add(friendId);
    if (fail) throw StateError('模擬讀取失敗');
    return super.readFriendAccount(friendId);
  }
}

class _RejectBank extends MemorySplitRepository {
  @override
  Future<void> setBankApp(
    BankAppChoice? choice, {
    List<String> favorites = const [],
  }) async {
    throw StateError('write failed');
  }
}

Future<void> _tap(WidgetTester t, String label) async {
  final target = find.text(label);
  if (target.evaluate().isEmpty) {
    final list = find
        .descendant(
          of: find.byType(ListView).first,
          matching: find.byType(Scrollable),
        )
        .first;
    t.state<ScrollableState>(list).position.jumpTo(0);
    await t.pumpAndSettle();
    await t.scrollUntilVisible(target, 180, scrollable: list);
  }
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  const self = quickMealSelfId;
  const two = {self: '我', 'lin': '小林'};
  const three = {self: '我', 'lin': '小林', 'chen': '小陳'};

  testWidgets('依保存份額標示平分尾差，換順序及名稱仍是同一人，整除不標示', (t) async {
    for (final people in [
      three,
      {'chen': '小陳', 'lin': '改名', self: '我'},
    ]) {
      final dinner = QuickMeal.recorded(
        id: 'old',
        createdAt: DateTime(2025),
        total: 100000,
        payerId: self,
        people: people,
        shares: const {self: 33333, 'lin': 33334, 'chen': 33333},
      );
      await showPage(
        t,
        MemorySplitRepository(),
        Scaffold(
          body: SingleChildScrollView(
            child: MealBreakdown(meal: dinner, insidePreview: true),
          ),
        ),
      );
      expect(find.textContaining('尾差'), findsOneWidget);
      final row = find.byKey(const ValueKey('meal-share-lin'));
      expect(
        find.descendant(of: row, matching: find.text(r'NT$333.34')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.text(r'含 NT$0.01 平分尾差')),
        findsOneWidget,
      );
    }
    final even = meal(self, {...three, 'an': '小安'}, 219600);
    await showPage(
      t,
      MemorySplitRepository(),
      QuickMealResultScreen(meal: even),
    );
    await _tap(t, '實付與找零明細');
    expect(find.textContaining('尾差'), findsNothing);
    expect(find.byKey(const ValueKey('meal-share-lin')), findsOneWidget);
  });

  testWidgets('個別提醒與整桌都先預覽，取消無動作，複製與畫面同文且僅含該筆資訊', (t) async {
    t.view.physicalSize = const Size(320, 540);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final repo = MemorySplitRepository();
    final lin = await repo.createFriend('小林');
    final an = await repo.createFriend('小安');
    await repo.setFriendAccount(lin, '822', '000123456789');
    final dinner = QuickMeal(
      id: 'saved',
      createdAt: DateTime(2026, 12, 1),
      mealDate: DateTime(2026, 11, 30),
      title: '餐廳私人名稱',
      total: 90000,
      payerId: self,
      people: {self: '我', lin: '小林', an: '小安'},
    );
    await repo.saveQuickMeal(dinner);
    await repo.setQuickMealPersonalExpense(dinner.id, true);
    final copies = <String>[], shares = <Object?>[];
    const share = MethodChannel('split_together/meal_share');
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(share, (call) async {
      shares.add(call.arguments);
      return null;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copies.add(call.arguments['text'] as String);
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(share, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });
    await showPage(
      t,
      repo,
      QuickMealResultScreen(meal: dinner),
      theme: darkTheme,
    );
    await _tap(t, '複製給小林');
    expect(find.text('附上計算說明'), findsNothing);
    const individual = '2026/11/30\n小林，請轉給我 NT\$300';
    expect(find.text(individual), findsOneWidget);
    expect(copies, isEmpty);
    await _tap(t, '取消');
    expect(copies, isEmpty);
    await _tap(t, '複製給小林');
    await _tap(t, '確認複製');
    expect(copies, [individual]);
    await _tap(t, '分享分帳清單');
    expect(find.text(dinner.shareText), findsOneWidget);
    expect(dinner.shareText, isNot(contains('餐廳私人名稱')));
    await _tap(t, '附上計算說明');
    final detailed = dinner.detailedShareText;
    expect(find.text(detailed), findsOneWidget);
    for (final private in [
      '餐廳私人名稱',
      '000123456789',
      '6789',
      '822',
      '我的支出',
      '已記入',
    ]) {
      expect(detailed, isNot(contains(private)));
    }
    expect(shares, isEmpty);
    await _tap(t, '附上計算說明');
    expect(find.text(dinner.shareText), findsOneWidget);
    expect(find.text(detailed), findsNothing);
    await _tap(t, '附上計算說明');
    await _tap(t, '取消');
    expect(copies, [individual]);
    await _tap(t, '分享分帳清單');
    expect(find.text(dinner.shareText), findsOneWidget);
    await _tap(t, '複製清單');
    await _tap(t, '分享分帳清單');
    await _tap(t, '附上計算說明');
    final preview = t.widget<Text>(find.text(detailed)).data!;
    await _tap(t, '複製清單');
    expect(copies, [individual, dinner.shareText, preview]);
    expect(shares, isEmpty);
    await _tap(t, '分享分帳清單');
    expect(find.text(dinner.shareText), findsOneWidget);
    await _tap(t, '附上計算說明');
    expect(find.text(preview), findsOneWidget);
    await _tap(t, '開啟系統分享');
    expect(shares, [preview]);
    await _tap(t, '複製簡版清單');
    expect(copies.last, dinner.shareText);
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    await _tap(t, '複製給小林');
    expect(find.text('附上計算說明'), findsNothing);
    expect(find.text(individual), findsOneWidget);
    await _tap(t, '確認複製');
    expect(copies.last, individual);
    expect(
      (await repo.load()).quickMeals.single.recordedAsPersonalExpense,
      isTrue,
    );
    expect((await repo.load()).quickMeals.single.sameContents(dinner), isTrue);
    expect(t.takeException(), isNull);
  });

  testWidgets('官方頁面開啟失敗只提示該頁並可查看原款項，不自動複製', (t) async {
    final repo = MemorySplitRepository();
    await repo.setBankApp(
      const BankAppChoice(id: 'tw.gov.post.mpost', label: '行動郵局'),
    );
    final calls = <String>[];
    const bank = MethodChannel('split_together/bank_launcher');
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(bank, (call) async {
      calls.add(call.method);
      return false;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(bank, null));
    await showPage(
      t,
      repo,
      QuickMealResultScreen(meal: meal('lin', two, 60000)),
    );
    await _tap(t, '從 App Store 查看行動郵局');
    expect(find.textContaining('無法開啟銀行官方頁面'), findsOneWidget);
    expect(find.text('切換銀行'), findsOneWidget);
    await _tap(t, '查看轉帳資訊');
    expect(find.text(r'轉給小林 NT$300'), findsOneWidget);
    expect(calls, ['openOfficialPage']);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('儲存銀行偏好失敗另給提示，沒有嘗試開啟或複製', (t) async {
    final repo = _RejectBank();
    final calls = <String>[];
    const bank = MethodChannel('split_together/bank_launcher');
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(bank, (call) async {
      calls.add(call.method);
      return false;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(bank, null));
    await showPage(
      t,
      repo,
      QuickMealResultScreen(meal: meal('lin', two, 60000)),
    );
    await _tap(t, '選擇我的轉帳 App');
    await _tap(t, '行動郵局');
    expect(find.textContaining('無法儲存銀行選擇'), findsOneWidget);
    expect(find.textContaining('無法開啟'), findsNothing);
    expect((await repo.load()).bankApp, isNull);
    expect(calls, isEmpty);
    await _tap(t, '切換銀行');
    expect(find.text('選擇轉帳銀行'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('同時有應付和應收時分列兩種方向、對象與金額；只突出轉帳操作', (tester) async {
    await showPage(
      tester,
      MemorySplitRepository(),
      QuickMealResultScreen(meal: _MealWithBothDirections()),
    );
    expect(find.text(r'你要轉出 NT$200'), findsOneWidget);
    expect(find.text(r'轉給阿明 NT$100'), findsOneWidget);
    expect(find.text(r'轉給小美 NT$100'), findsOneWidget);
    expect(find.text(r'這餐你應收 NT$200'), findsOneWidget);
    expect(find.text(r'小林 要轉給你 NT$200'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('選擇我的轉帳 App'), 160);
    expect(find.widgetWithText(FilledButton, '選擇我的轉帳 App'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '分享分帳清單'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('窄螢幕已儲存結果保留編輯與唯一主操作，收款資料和餐費排在自己的銀行之前', (tester) async {
    tester.view.physicalSize = const Size(320, 540);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final repo = MemorySplitRepository();
    final id = await repo.createFriend('小林');
    final dinner = meal(id, {self: '我', id: '小林'}, 60000);
    await repo.saveQuickMeal(dinner);
    await showPage(
      tester,
      repo,
      QuickMealResultScreen(meal: dinner),
      theme: darkTheme,
    );
    final edit = find.byTooltip('編輯這餐');
    expect(tester.getSize(edit).height, greaterThanOrEqualTo(48));
    final summary = find.text(r'你要轉出 NT$300');
    final share = find.text(r'你的餐費 NT$300');
    final scroll = find
        .descendant(
          of: find.byType(ListView).first,
          matching: find.byType(Scrollable),
        )
        .first;
    expect(summary.hitTestable(), findsOneWidget);
    final heading = tester.widget<Text>(summary).style!;
    await tester.scrollUntilVisible(share, 120, scrollable: scroll);
    final cost = tester.widget<Text>(share).style!;
    expect(cost.fontSize, lessThan(heading.fontSize!));
    expect(cost.fontFeatures, heading.fontFeatures);
    await tester.pumpAndSettle();
    final position = tester.state<ScrollableState>(scroll).position;
    final costTop = position.pixels + tester.getTopLeft(share).dy;
    final transfer = find.text('我的轉帳 App');
    await tester.scrollUntilVisible(transfer, 120, scrollable: scroll);
    await tester.pumpAndSettle();
    expect(costTop, lessThan(position.pixels + tester.getTopLeft(transfer).dy));
    await tester.scrollUntilVisible(
      find.text('選擇我的轉帳 App'),
      120,
      scrollable: scroll,
    );
    expect(find.byType(FilledButton), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('小螢幕深色大字先讀到本人應付金額，再讀到完整的長姓名', (tester) async {
    tester.view.physicalSize = const Size(320, 540);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    const name = '阿明（這次聚餐的先付款人與聚餐聯絡窗口）';
    final dinner = meal('lin', {self: '我', 'lin': name}, Money.maxMinor);
    final expected = Money.format(dinner.selfShare);
    await showPage(
      tester,
      MemorySplitRepository(),
      QuickMealResultScreen(meal: dinner),
      theme: darkTheme,
    );
    final heading = find.byKey(const ValueKey('meal-personal-summary'));
    expect(tester.getSemantics(heading).label.trim(), '你要轉出 $expected');
    expect(tester.getBottomRight(heading).dy, lessThan(540));
    expect(find.text('轉給$name $expected'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('我先付時醒目顯示扣除自付份額後的應收總額，並從主按鈕分享清單', (tester) async {
    final dinner = meal(self, three, 90000);
    final sent = <MethodCall>[];
    const shareChannel = MethodChannel('split_together/meal_share');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(shareChannel, (call) async {
      sent.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(shareChannel, null));
    await showPage(
      tester,
      MemorySplitRepository(),
      QuickMealResultScreen(meal: dinner),
    );
    expect(find.text(r'這餐你應收 NT$600').hitTestable(), findsOneWidget);
    expect(find.byKey(const ValueKey('meal-bank-open')), findsNothing);
    final button = find.widgetWithText(FilledButton, '分享分帳清單');
    expect(button.hitTestable(), findsOneWidget);
    expect(sent, isEmpty);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
    expect(find.text(dinner.shareText), findsOneWidget);
    await tester.tap(find.text('開啟系統分享'));
    await tester.pumpAndSettle();
    expect(sent.single.method, 'shareText');
    expect(sent.single.arguments, dinner.shareText);
  });

  testWidgets('Windows 仍顯示應轉金額並可複製清單，隱藏無法開啟的銀行入口', (tester) async {
    final dinner = meal('lin', two, 60000);
    final copied = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await showPage(
      tester,
      MemorySplitRepository(),
      QuickMealResultScreen(meal: dinner),
    );
    expect(find.text(r'你要轉給小林 NT$300').hitTestable(), findsOneWidget);
    expect(find.byKey(const ValueKey('meal-bank-open')), findsNothing);
    await tester.scrollUntilVisible(find.text('複製簡版清單'), 120);
    await tester.tap(find.text('複製簡版清單'));
    await tester.pumpAndSettle();
    expect(copied.single, dinner.shareText);
    await tester.scrollUntilVisible(find.text('複製姓名與金額'), -120);
    await tester.pumpAndSettle();
    await tester.tap(find.text('複製姓名與金額'));
    await tester.pumpAndSettle();
    expect(copied.last, r'轉給小林 NT$300');
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('本人與猴子同名但未出席，保留整桌清單、分享與每人實際收付說明', (t) async {
    t.view.physicalSize = const Size(320, 540);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final repo = MemorySplitRepository();
    await repo.setDefaultName('猴子');
    final monkey = await repo.createFriend('猴子');
    final ming = await repo.createFriend('己銘');
    final lun = await repo.createFriend('倫');
    final dinner = QuickMeal(
      id: 'friends-only',
      createdAt: DateTime(2026, 12, 5),
      total: 91500,
      people: {monkey: '猴子', ming: '己銘', lun: '倫'},
      payments: {monkey: 45000, ming: 33000, lun: 13500},
    );
    await repo.saveQuickMeal(dinner);
    await showPage(t, repo, QuickMealResultScreen(meal: dinner));
    expect(find.text('你未參與這餐').hitTestable(), findsOneWidget);
    expect(find.text('這餐你不用轉帳'), findsNothing);
    expect(find.textContaining('應轉金額'), findsNothing);
    expect(find.textContaining('你應收'), findsNothing);
    expect(find.textContaining('記入我的支出'), findsNothing);
    expect(find.byKey(const ValueKey('meal-bank-open')), findsNothing);
    await _tap(t, '分享分帳清單');
    expect(find.text(dinner.shareText), findsOneWidget);
    await _tap(t, '附上計算說明');
    expect(find.text(dinner.detailedShareText), findsOneWidget);
    final explanation = dinner.detailedShareText.split('\n計算說明\n').last;
    expect(
      explanation.split('\n'),
      unorderedEquals([
        r'猴子｜分攤 NT$305，已付 NT$450 · 應收 NT$145',
        r'己銘｜分攤 NT$305，已付 NT$330 · 應收 NT$25',
        r'倫｜分攤 NT$305，已付 NT$135 · 應付 NT$170',
      ]),
    );
    expect(dinner.detailedShareText, isNot(contains('找零')));
    await _tap(t, '取消');
    await _tap(t, '為什麼這樣轉？');
    for (final (to, name, amount) in [
      (monkey, '猴子', r'NT$145'),
      (ming, '己銘', r'NT$25'),
    ]) {
      final row = find.byKey(ValueKey((lun, to)));
      expect(
        find.descendant(of: row, matching: find.text('倫 → $name')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.text(amount)),
        findsOneWidget,
      );
    }
    for (final (id, detail) in [
      (monkey, r'已付 NT$450 · 應收 NT$145'),
      (ming, r'已付 NT$330 · 應收 NT$25'),
      (lun, r'已付 NT$135 · 應付 NT$170'),
    ]) {
      final row = find.byKey(ValueKey('meal-share-$id'));
      for (final text in ['應分攤', r'NT$305', detail]) {
        expect(
          find.descendant(of: row, matching: find.text(text)),
          findsOneWidget,
        );
      }
    }
    final saved = (await repo.load()).quickMeals.single;
    expect(saved.recordedAsPersonalExpense, isFalse);
    expect(saved.sameContents(dinner), isTrue);
    expect(t.takeException(), isNull);
  });

  testWidgets('本人已出席且不用轉帳時保留零額提示', (tester) async {
    final noPayment = [
      meal('!', {self: '我', '!': '小林'}, 1), // 這一分由付款人分攤。
      meal(self, two, 1), // 我先付且自己分攤全部。
    ];
    for (final dinner in noPayment) {
      await showPage(
        tester,
        MemorySplitRepository(),
        QuickMealResultScreen(meal: dinner),
      );
      expect(find.text('這餐你不用轉帳').hitTestable(), findsOneWidget);
      expect(find.text(r'應轉金額 NT$0').hitTestable(), findsOneWidget);
      expect(
        find.textContaining('本餐 ${Money.format(dinner.total)} ·'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('meal-bank-open')), findsNothing);
      expect(
        find.byKey(const ValueKey('meal-bank-copy-account')),
        findsNothing,
      );
      expect(find.widgetWithText(FilledButton, '分享分帳清單'), findsNothing);
    }
  });

  testWidgets('同名收款人依 ID 複製，帳號讀取失敗不改剪貼簿', (t) async {
    final repo = _AccountReadRepository();
    final a = await repo.createFriend('小林'), b = await repo.createFriend('小林');
    const fake = '000000004321';
    await repo.setFriendAccount(a, '822', fake);
    final dinner = QuickMeal(
      id: 'pair',
      createdAt: DateTime(2026),
      total: 60000,
      people: {self: '我', a: '小林', b: '小林'},
      payments: {a: 30000, b: 30000},
    );
    const channel = MethodChannel('split_together/bank_launcher');
    final messenger = t.binding.defaultBinaryMessenger;
    final writes = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      writes.add(call.arguments as String);
      return null;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') writes.add('unexpected');
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });
    await showPage(t, repo, QuickMealResultScreen(meal: dinner));
    expect(find.textContaining('末四碼 4321'), findsOneWidget);
    expect(find.text('轉帳前請向朋友確認收款帳號。'), findsOneWidget);
    await _tap(t, '複製姓名與金額');
    expect(repo.reads, isEmpty);
    expect(writes, [r'轉給小林 NT$100']);
    await _tap(t, '複製小林的轉帳資訊');
    expect(repo.reads, [a]);
    final hint = t.getSemantics(find.text('複製小林的轉帳資訊')).hint;
    expect(hint, contains('末四碼 4321'));
    expect(hint, contains(r'NT$100'));
    expect(hint, isNot(contains(fake)));
    expect(find.textContaining('無法複製小林'), findsOneWidget);
    expect(writes, [r'轉給小林 NT$100']);
    repo.fail = false;
    await _tap(t, '複製小林的轉帳資訊');
    expect(writes.last, contains(fake));
    expect(find.textContaining(fake), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('非 Android 有帳號仍清楚標示只複製姓名與金額，保留獨立帳號按鈕', (t) async {
    final repo = _AccountReadRepository();
    final a = await repo.createFriend('甲');
    await repo.setFriendAccount(a, '822', '000000004321');
    final writes = <String>[];
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        writes.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await showPage(
      t,
      repo,
      QuickMealResultScreen(meal: meal(a, {self: '我', a: '甲'}, 60000)),
    );
    expect(find.textContaining('末四碼 4321'), findsOneWidget);
    expect(find.textContaining('向朋友確認收款帳號'), findsNothing);
    expect(find.text('複製甲的收款帳號'), findsOneWidget);
    await _tap(t, '複製姓名與金額');
    expect(writes, [r'轉給甲 NT$300']);
    expect(repo.reads, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('兩位各收一百元，具名複製與切換自己的銀行互不影響', (tester) async {
    final repo = MemorySplitRepository();
    final lin = await repo.createFriend('小林');
    final an = await repo.createFriend('小安');
    const number = '000123456789';
    await repo.setFriendAccount(lin, '822', number);
    await repo.setBankApp(
      const BankAppChoice(id: 'tw.gov.post.mpost', label: '行動郵局'),
    );
    final dinner = QuickMeal(
      id: 'pair',
      createdAt: DateTime.utc(2026),
      total: 60000,
      people: {self: '我', lin: '小林', an: '小安'},
      payments: {lin: 30000, an: 30000},
    );
    await repo.saveQuickMeal(dinner);
    const bank = MethodChannel('split_together/bank_launcher');
    final calls = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(bank, (c) async {
      calls.add(c);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(bank, null));
    await showPage(
      tester,
      repo,
      QuickMealResultScreen(meal: dinner),
      theme: darkTheme,
    );
    Future<void> tap(String label) async {
      final target = find.text(label);
      final scroll = find
          .descendant(
            of: find.byType(ListView).first,
            matching: find.byType(Scrollable),
          )
          .first;
      tester.state<ScrollableState>(scroll).position.jumpTo(0);
      await tester.pumpAndSettle();
      if (target.evaluate().isEmpty) {
        await tester.scrollUntilVisible(target, 120, scrollable: scroll);
      }
      await Scrollable.ensureVisible(tester.element(target), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    expect(find.text(r'轉給小林 NT$100'), findsOneWidget);
    expect(find.text(r'轉給小安 NT$100'), findsOneWidget);
    expect(find.text('822 中國信託 · 末四碼 6789'), findsOneWidget);
    expect(find.text('尚未儲存收款帳號'), findsOneWidget);
    expect(find.text('複製小安的收款帳號'), findsNothing);
    expect(find.textContaining(number), findsNothing);
    expect(find.bySemanticsLabel('複製小林的轉帳資訊'), findsOneWidget);
    expect(find.bySemanticsLabel('複製小安的姓名與金額'), findsOneWidget);
    await tap('切換我的銀行');
    await tap('台新行動銀行');
    expect(find.text('開啟我的台新行動銀行 App'), findsOneWidget);
    expect(calls, isEmpty);
    await tap('複製小林的轉帳資訊');
    expect(find.text('已複製小林的轉帳資訊，含收款帳號。'), findsOneWidget);
    expect(
      tester.getSemantics(find.text('已複製小林的轉帳資訊，含收款帳號。')).label,
      contains('已複製小林'),
    );
    expect(find.text('822 中國信託 · 末四碼 6789'), findsOneWidget);
    expect(find.textContaining(number), findsNothing);
    await tap('複製姓名與金額');
    expect(find.text('已複製小安的姓名與金額。'), findsOneWidget);
    expect(
      tester.getSemantics(find.text('已複製小安的姓名與金額。')).label,
      contains('已複製小安'),
    );
    expect(calls.map((c) => (c.method, c.arguments)), [
      ('copyTransferInfo', '轉給小林 NT\$100\n822 中國信託 $number'),
      ('copyTransferInfo', r'轉給小安 NT$100'),
    ]);
    expect(dinner.shareText, isNot(contains(number)));
    expect((await repo.load()).quickMeals.single.shareText, dinner.shareText);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('歷史結果顯示拆給兩位收款人的金額、各自帳號與同一份分享清單', (tester) async {
    final repo = MemorySplitRepository();
    final a = await repo.createFriend('A');
    final b = await repo.createFriend('B');
    const accountA = '000111222333';
    const accountB = '000444555666';
    await repo.setFriendAccount(a, '822', accountA);
    await repo.setFriendAccount(b, '812', accountB);
    const bankChoice = BankAppChoice(id: 'tw.gov.post.mpost', label: '行動郵局');
    await repo.setBankApp(bankChoice);
    final dinner = QuickMeal(
      id: 'multi',
      total: 219600,
      createdAt: DateTime(2026, 10, 3),
      people: {a: 'A', b: 'B', quickMealGuestId('multi', 1): 'C', self: '我'},
      payments: {a: 60000, b: 160000},
      changeReceived: {b: 400},
    );
    await repo.saveQuickMeal(dinner);

    const bank = MethodChannel('split_together/bank_launcher');
    const share = MethodChannel('split_together/meal_share');
    final bankCalls = <MethodCall>[];
    final shareTexts = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(bank, (call) async {
      bankCalls.add(call);
      return call.method == 'openApp' ? true : null;
    });
    messenger.setMockMethodCallHandler(share, (call) async {
      shareTexts.add(call.arguments as String);
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(bank, null);
      messenger.setMockMethodCallHandler(share, null);
    });
    await showPage(tester, repo, const QuickMealHistoryScreen());
    expect(find.textContaining('A、B 先付'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('meal-history-multi')));
    await tester.pumpAndSettle();
    expect(find.text(r'你要轉出 NT$549'), findsOneWidget);
    expect(find.text(r'轉給A NT$51'), findsOneWidget);
    expect(find.text(r'轉給B NT$498'), findsOneWidget);

    final scroll = find
        .descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        )
        .first;
    Future<void> tapDown(Finder target) async {
      if (target.evaluate().isEmpty) {
        await tester.scrollUntilVisible(target, 150, scrollable: scroll);
      }
      await Scrollable.ensureVisible(tester.element(target), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tapDown(find.text('複製A的收款帳號'));
    await tapDown(find.text('複製B的收款帳號'));
    await tapDown(find.text('開啟我的行動郵局 App'));
    expect(bankCalls.map((c) => (c.method, c.arguments)), [
      ('copyAccount', accountA),
      ('copyAccount', accountB),
      ('openApp', bankChoice.id),
    ]);
    expect(
      (await repo.load()).quickMeals.single.recordedAsPersonalExpense,
      isFalse,
    );
    await tapDown(find.text('分享分帳清單'));
    expect(shareTexts, isEmpty);
    expect(find.text(dinner.shareText), findsOneWidget);
    await tester.tap(find.text('開啟系統分享'));
    await tester.pumpAndSettle();
    expect(shareTexts.single, dinner.shareText);
    for (final account in [accountA, accountB]) {
      expect(shareTexts.single, isNot(contains(account)));
    }
    await tester.scrollUntilVisible(
      find.text(r'你的餐費 NT$549'),
      -150,
      scrollable: scroll,
    );
    expect(find.text(r'你的餐費 NT$549'), findsOneWidget);
    await tapDown(find.text('記入我的支出'));
    expect(
      (await repo.load()).personalExpenses(dinner.createdAt).monthTotal,
      54900,
    );
    final first = find.byKey(ValueKey((self, a)));
    await tester.scrollUntilVisible(first, 160, scrollable: scroll);
    expect(
      find.descendant(of: first, matching: find.text(r'NT$51')),
      findsOneWidget,
    );
    final second = find.byKey(ValueKey((self, b)));
    expect(
      find.descendant(of: second, matching: find.text(r'NT$498')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('沒先付的人拿到四元找零，結果和分享說明列出每人分攤及應收付', (tester) async {
    final dinner = QuickMeal(
      id: 'change',
      total: 219600,
      createdAt: DateTime(2026, 10, 4),
      people: const {'a': 'A', 'b': 'B', self: 'C', 'd': 'D'},
      payments: const {'a': 60000, 'b': 160000},
      changeReceived: const {self: 400},
    );
    await showPage(
      tester,
      MemorySplitRepository(),
      QuickMealResultScreen(meal: dinner),
    );
    expect(find.text(r'你要轉給B NT$553'), findsOneWidget);
    final row = find.byKey(const ValueKey('meal-share-@self'));
    final scroll = find
        .descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        )
        .first;
    expect(row, findsNothing);
    final details = find.text('實付與找零明細');
    await tester.scrollUntilVisible(details, 160, scrollable: scroll);
    await Scrollable.ensureVisible(tester.element(details), alignment: 0.5);
    await tester.pumpAndSettle();
    final transfer = find.byKey(const ValueKey((self, 'b')));
    expect(transfer, findsOneWidget);
    expect(row, findsNothing);
    await tester.tap(details);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(row, 160, scrollable: scroll);
    expect(
      find.descendant(of: row, matching: find.text(r'NT$549')),
      findsOneWidget,
    );
    const reason = r'自己的餐費 NT$549，加上拿到的找零 NT$4，共需補 NT$553';
    for (final (id, text) in [
      ('a', r'已付 NT$600 · 應收 NT$51'),
      ('b', r'已付 NT$1,600 · 應收 NT$1,051'),
      (self, reason),
      ('d', r'已付 NT$0 · 應付 NT$549'),
    ]) {
      expect(
        find.descendant(
          of: find.byKey(ValueKey('meal-share-$id')),
          matching: find.text(text),
        ),
        findsOneWidget,
      );
    }
    expect(find.textContaining(r'找零 NT$0'), findsNothing);
    expect(dinner.netPaidBy(self), -400);
    expect(
      dinner.detailedShareText.split('\n計算說明\n').last.split('\n'),
      unorderedEquals([
        r'A｜分攤 NT$549，已付 NT$600 · 應收 NT$51',
        r'B｜分攤 NT$549，已付 NT$1,600 · 應收 NT$1,051',
        'C｜未先付，$reason',
        r'D｜分攤 NT$549，已付 NT$0 · 應付 NT$549',
      ]),
    );
    await tester.ensureVisible(details);
    await tester.pumpAndSettle();
    await tester.tap(details);
    await tester.pumpAndSettle();
    expect(row, findsNothing);
    expect(transfer, findsOneWidget);
    await _tap(tester, '分享分帳清單');
    await _tap(tester, '附上計算說明');
    expect(find.text(dinner.detailedShareText), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('我與別人一起先付時列出應收來源；已結清時不顯示轉帳入口', (tester) async {
    final dinner = QuickMeal(
      id: 'collect',
      total: 219600,
      createdAt: DateTime(2026, 10, 5),
      people: const {'a': 'A', self: 'B', 'c': 'C', 'd': 'D'},
      payments: const {'a': 60000, self: 160000},
      changeReceived: const {self: 400},
    );
    await showPage(
      tester,
      MemorySplitRepository(),
      QuickMealResultScreen(meal: dinner),
    );
    expect(
      dinner.detailedShareText,
      contains(r'B｜分攤 NT$549，先付 NT$1,600，拿到找零 NT$4，實際墊付 NT$1,596，應收 NT$1,047'),
    );
    expect(find.text(r'這餐你應收 NT$1,047'), findsOneWidget);
    expect(find.text(r'C 要轉給你 NT$549'), findsOneWidget);
    expect(find.text(r'D 要轉給你 NT$498'), findsOneWidget);
    expect(find.byKey(const ValueKey('meal-bank-open')), findsNothing);
    expect(find.widgetWithText(FilledButton, '分享分帳清單'), findsOneWidget);

    final settled = QuickMeal(
      id: 'settled',
      total: 60000,
      createdAt: dinner.createdAt,
      people: two,
      payments: const {self: 30000, 'lin': 30000},
    );
    await showPage(
      tester,
      MemorySplitRepository(),
      QuickMealResultScreen(meal: settled),
    );
    expect(find.text('這餐你不用轉帳'), findsOneWidget);
    expect(find.text('這一餐沒有需要轉帳的款項。'), findsOneWidget);
    expect(find.byKey(const ValueKey('meal-bank-open')), findsNothing);
  });

  testWidgets('範例的付款按鈕僅供辨識，回到真實聚餐後資料與轉帳設定仍保持原狀', (tester) async {
    final repo = MemorySplitRepository();
    const choice = BankAppChoice(id: 'example.app', label: '原有 App');
    await repo.setBankApp(choice);
    final calls = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    for (final name in [
      'split_together/bank_launcher',
      'split_together/meal_share',
    ]) {
      final channel = MethodChannel(name);
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    }
    await showPage(tester, repo, const QuickMealExampleScreen());
    expect(find.text(r'NT$600'), findsOneWidget);
    expect(find.text('我、小林'), findsOneWidget);
    await tester.tap(find.text('看範例結果'));
    await tester.pumpAndSettle();
    expect(find.text(r'你要轉給小林 NT$300'), findsOneWidget);
    expect(find.textContaining('已儲存'), findsNothing);
    expect(find.textContaining('已付款'), findsNothing);
    final exampleButton = find.widgetWithText(FilledButton, '選擇我的轉帳 App');
    expect(tester.widget<FilledButton>(exampleButton).onPressed, isNull);
    await tester.tap(exampleButton);
    await tester.pumpAndSettle();
    expect(find.text('分享分帳清單'), findsNothing);
    expect(find.text('複製清單'), findsNothing);
    expect(find.text('複製簡版清單'), findsNothing);
    await tester.tap(find.text('開始聚餐分帳'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsWidgets);
    final amount = tester.widget<TextField>(
      find.byKey(const ValueKey('meal-amount')),
    );
    expect(amount.controller!.text, isEmpty);
    final attendee = tester.widget<FilterChip>(
      find.byKey(const ValueKey('meal-attendee-@self')),
    );
    expect(attendee.selected, isFalse);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(calls, isEmpty);
    final data = await repo.load();
    expect(data.quickMeals, isEmpty);
    expect(data.groups, isEmpty);
    expect(data.friends, isEmpty);
    expect(data.bankApp?.id, choice.id);
  });
}
