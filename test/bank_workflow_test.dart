import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:split_together/app.dart';
import 'package:split_together/data/memory_repository.dart';
import 'package:split_together/domain.dart';

const launcher = MethodChannel('split_together/bank_launcher');

Future<void> tapLabel(WidgetTester tester, String label) async {
  final target = find.text(label);
  if (target.evaluate().isEmpty) {
    final scrollable = find
        .descendant(
          of: find.byType(ListView).first,
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(target, 180, scrollable: scrollable);
  }
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> start(
  WidgetTester tester,
  MemorySplitRepository repo,
  TargetPlatform platform,
) async {
  debugDefaultTargetPlatformOverride = platform;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  tester.view.physicalSize = const Size(460, 960);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(SplitTogetherApp(repository: repo));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Android 可選取自己的 App，複製帳號和開啟 App 是獨立動作，回來後仍未記錄還款', (tester) async {
    final repo = MemorySplitRepository();
    const fixture = '0000000012';
    final id = await repo.createGroupWithMembers('旅伴', '旅遊', [
      const MemberDraft(
        name: '小禾',
        saveAsFriend: true,
        bankCode: '700',
        accountNumber: fixture,
      ),
    ]);
    final g = (await repo.load()).groups.single;
    final friend = g.members.singleWhere((m) => !m.isSelf);
    final now = DateTime.utc(2026, 1);
    await repo.saveExpense(
      id,
      Expense(
        id: 'e',
        title: '車票',
        amount: 45000,
        payerId: friend.id,
        method: SplitMethod.equal,
        category: '交通',
        spentAt: now,
        note: '',
        createdAt: now,
        updatedAt: now,
        shares: {g.self.id: 45000},
        inputs: const {},
      ),
    );
    final calls = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(launcher, (call) async {
      calls.add(call);
      return switch (call.method) {
        'openApp' => true,
        'copyAccount' || 'copyTransferInfo' => null,
        _ => fail('Unexpected action ${call.method}'),
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));
    await start(tester, repo, TargetPlatform.android);
    await tapLabel(tester, '設定');
    await tapLabel(tester, '常用轉帳 App');
    await tapLabel(tester, '新增銀行');
    expect(find.text('台新行動銀行'), findsOneWidget);
    await tapLabel(tester, '中國信託行動銀行');
    expect((await repo.load()).bankApp?.id, 'com.chinatrust.mobilebank');
    expect(calls, isEmpty);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tapLabel(tester, '群組');
    await tapLabel(tester, '旅伴');
    await tapLabel(tester, '查看還款建議');
    String? sharedList;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        sharedList = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tapLabel(tester, '複製還款清單');
    await tapLabel(tester, '確認複製');
    expect(sharedList, '旅伴｜建議還款清單\n我 → 小禾　NT\$450');
    await tapLabel(tester, '登記已付款');
    expect(find.textContaining('末四碼 0012'), findsOneWidget);
    expect(find.textContaining(fixture), findsNothing);
    final paid = find.byKey(const ValueKey('repayment-amount'));
    await tester.ensureVisible(paid);
    await tester.enterText(paid, '100');
    await tester.pumpAndSettle();
    final copy = find.text('複製小禾的轉帳資訊');
    expect(tester.getTopLeft(paid).dy, lessThan(tester.getTopLeft(copy).dy));
    await tapLabel(tester, '複製小禾的轉帳資訊');
    expect(calls.last.method, 'copyTransferInfo');
    expect(calls.last.arguments, '轉給小禾 NT\$100\n700 中華郵政 $fixture');
    expect(find.text('已複製小禾的轉帳資訊，含收款帳號。'), findsOneWidget);
    expect(find.textContaining(fixture), findsNothing);
    await tapLabel(tester, '複製小禾的收款帳號');
    expect(calls.last.method, 'copyAccount');
    expect(calls.last.arguments, fixture);
    await tapLabel(tester, '開啟我的中國信託行動銀行 App');
    expect(calls.last.method, 'openApp');
    expect(calls.last.arguments, 'com.chinatrust.mobilebank');
    expect((await repo.load()).groups.single.repayments, isEmpty);
  });

  testWidgets('搜尋內建名單、取消、新增、切換與移除都不呼叫 Android，也不沿用未知舊選擇', (tester) async {
    final repo = MemorySplitRepository();
    await repo.setBankApp(const BankAppChoice(id: 'unknown', label: '舊錢包'));
    final calls = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(launcher, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));
    await start(tester, repo, TargetPlatform.android);
    await tapLabel(tester, '設定');
    expect(find.text('舊錢包'), findsNothing);
    await tapLabel(tester, '常用轉帳 App');
    await tapLabel(tester, '新增銀行');
    await tester.enterText(find.byType(TextField), '找不到');
    await tester.pumpAndSettle();
    expect(find.textContaining('找不到符合'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect((await repo.load()).bankApp?.id, 'unknown');
    await tapLabel(tester, '新增銀行');
    await tester.enterText(find.byType(TextField), '臺新銀行');
    await tester.pumpAndSettle();
    expect(find.text('台新行動銀行'), findsOneWidget);
    expect(find.text('中國信託行動銀行'), findsNothing);
    await tester.enterText(find.byType(TextField), '822');
    await tester.pumpAndSettle();
    expect(find.text('行動郵局'), findsNothing);
    await tapLabel(tester, '中國信託行動銀行');
    await tapLabel(tester, '新增銀行');
    await tapLabel(tester, '行動郵局');
    expect((await repo.load()).bankApp?.id, 'com.chinatrust.mobilebank');
    await tapLabel(tester, '設為預設');
    expect((await repo.load()).bankApp?.id, 'tw.gov.post.mpost');
    await tester.tap(find.byTooltip('移除行動郵局'));
    await tester.pumpAndSettle();
    expect((await repo.load()).bankApp, isNull);
    expect((await repo.load()).favoriteBankIds, ['com.chinatrust.mobilebank']);
    expect(calls, isEmpty);
  });

  testWidgets('iOS 常用銀行與自訂捷徑使用各自對應的入口', (tester) async {
    final repo = MemorySplitRepository();
    await start(tester, repo, TargetPlatform.iOS);
    await tapLabel(tester, '設定');
    await tapLabel(tester, '我的轉帳 App');
    expect(find.text('選擇其他已安裝的 App'), findsNothing);
    expect(find.text('從 App Store 開啟，或使用自己的捷徑'), findsOneWidget);
    await tapLabel(tester, '使用我的捷徑');
    await tester.enterText(find.byType(TextField), '我的銀行 & 郵局');
    await tester.pumpAndSettle();
    await tapLabel(tester, '使用捷徑');
    expect((await repo.load()).bankApp?.id, 'ios-shortcut:我的銀行 & 郵局');
    await tapLabel(tester, '我的轉帳 App');
    await tapLabel(tester, '清除預設選擇');
    expect((await repo.load()).bankApp, isNull);
  });
}
