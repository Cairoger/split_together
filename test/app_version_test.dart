import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:split_together/app.dart';
import 'package:split_together/data/memory_repository.dart';

Future<void> openAbout(WidgetTester tester) async {
  await tester.tap(find.text('設定'));
  await tester.pumpAndSettle();
  final list = find.descendant(
    of: find.byType(ListView),
    matching: find.byType(Scrollable),
  );
  await tester.scrollUntilVisible(find.text('關於帳本'), 220, scrollable: list);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('設定依用途分組，每個入口只出現一次', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(500, 1600);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      SplitTogetherApp(repository: MemorySplitRepository()),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('設定'));
    await tester.pumpAndSettle();
    double last = -1;
    for (final name in [
      '朋友與轉帳',
      '常用朋友',
      '常用轉帳 App',
      '帳本與教學',
      '備份與還原',
      '重看分帳教學',
      '個人偏好',
      '我的預設名稱',
      '外觀',
      '關於帳本',
    ]) {
      final target = find.text(name);
      expect(target, findsOneWidget);
      final top = tester.getTopLeft(target).dy;
      expect(top, greaterThan(last));
      last = top;
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('關於帳本顯示安裝版本與組建，讀取失敗時不顯示舊版本', (tester) async {
    const channel = MethodChannel('dev.fluttercommunity.plus/package_info');
    final messenger = tester.binding.defaultBinaryMessenger;
    var available = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'getAll');
      if (!available) throw PlatformException(code: 'unavailable');
      return {'version': '1.1.0', 'buildNumber': '2'};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      SplitTogetherApp(repository: MemorySplitRepository()),
    );
    await tester.pumpAndSettle();
    await openAbout(tester);
    expect(find.textContaining('無法取得版本資訊'), findsOneWidget);
    expect(find.textContaining('1.0.0'), findsNothing);
    expect(find.textContaining('1.1.0'), findsNothing);

    await tester.tap(find.text('聚餐'));
    await tester.pumpAndSettle();
    available = true;
    await openAbout(tester);
    expect(find.text('SplitTogether · 版本 1.1.0（組建 2）'), findsOneWidget);

    await tester.tap(find.text('聚餐'));
    await tester.pumpAndSettle();
    PackageInfo.setMockInitialValues(
      appName: 'SplitTogether',
      packageName: 'com.example.split_together',
      version: '2.3.4',
      buildNumber: '17',
      buildSignature: '',
    );
    await openAbout(tester);
    expect(find.text('SplitTogether · 版本 2.3.4（組建 17）'), findsOneWidget);
    expect(find.text('正式版套件'), findsNothing);
    expect(find.textContaining('來源 commit'), findsNothing);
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
    Future<void> copy() async {
      final button = find.text('複製版本資訊');
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    await copy();
    expect(copied.single, 'SplitTogether · 版本 2.3.4（組建 17）');
    await tester.tap(find.text('聚餐'));
    await tester.pumpAndSettle();
    PackageInfo.setMockInitialValues(
      appName: 'SplitTogether Preview',
      packageName: 'com.example.split_together.preview',
      version: '2.3.4',
      buildNumber: '18',
      buildSignature: '',
    );
    await openAbout(tester);
    expect(find.text('Preview 試用版'), findsOneWidget);
    const source = String.fromEnvironment('PREVIEW_SOURCE');
    final expected = [
      'SplitTogether · 版本 2.3.4（組建 18）',
      'Preview 試用版',
      if (RegExp(r'^[0-9a-fA-F]{12}$').hasMatch(source)) '來源 commit · $source',
    ];
    expect(
      find.textContaining('來源 commit'),
      expected.length == 3 ? findsOneWidget : findsNothing,
    );
    await copy();
    expect(copied, hasLength(2));
    expect(copied.last, expected.join('\n'));
    expect(find.text('正式版套件'), findsNothing);
  });
}
