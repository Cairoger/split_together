import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:split_together/app_theme.dart';
import 'package:split_together/domain.dart';
import 'package:split_together/screens/meal_image_screen.dart';
import 'package:split_together/warm_ui.dart';

const _channel = MethodChannel('split_together/meal_share');

void _recordCalls(WidgetTester t, List<MethodCall> calls, {bool fail = false}) {
  final messenger = t.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(_channel, (call) async {
    calls.add(call);
    if (fail) throw PlatformException(code: 'share-unavailable');
    return null;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
}

Future<void> _preview(
  WidgetTester t,
  QuickMeal meal, {
  bool narrow = false,
}) async {
  if (narrow) {
    t.view.physicalSize = const Size(320, 540);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }
  await t.pumpWidget(
    MaterialApp(
      theme: narrow ? darkTheme : lightTheme,
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(narrow ? 1.6 : 1)),
        child: MealImageScreen(meal: meal),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> _share(WidgetTester t) async {
  final button = find.text('分享圖片');
  await t.ensureVisible(button);
  await t.pumpAndSettle();
  await t.tap(button);
  await t.pump();
  // Flutter 的 PNG 編碼在繪圖執行緒進行，需等候真正的非同步結果。
  for (var i = 0; i < 100 && find.text('準備圖片中…').evaluate().isNotEmpty; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await t.pump(const Duration(milliseconds: 20));
  }
  await t.pumpAndSettle();
}

void main() {
  testWidgets('預覽不自動傳送，按分享才傳完整 PNG，包含未出席操作者的整桌建議', (t) async {
    final meal = QuickMeal(
      id: 'meal',
      createdAt: DateTime(2026, 12, 1),
      mealDate: DateTime(2026, 11, 30),
      title: '不公開的聚餐名稱',
      total: 91500,
      people: const {'a': '猴子', 'b': '己銘', 'c': '倫'},
      payments: const {'a': 45000, 'b': 33000, 'c': 13500},
    );
    final calls = <MethodCall>[];
    _recordCalls(t, calls);
    await _preview(t, meal);
    expect(calls, isEmpty);
    expect(find.text('2026/11/30 · 3 人平分'), findsOneWidget);
    expect(find.textContaining('不公開'), findsNothing);
    expect(find.textContaining('你'), findsNothing);
    expect(find.text('倫 → 猴子'), findsOneWidget);
    expect(find.text('倫 → 己銘'), findsOneWidget);
    expect(find.text(r'NT$145'), findsOneWidget);
    expect(find.text(r'NT$25'), findsOneWidget);
    expect(find.text(r'NT$305'), findsNWidgets(3));
    expect(find.byType(TableAvatar), findsNWidgets(3));
    final card = find
        .ancestor(
          of: find.byType(WarmPanel),
          matching: find.byType(RepaintBoundary),
        )
        .first;
    final size = t.getSize(card);
    await _share(t);
    expect(calls.single.method, 'shareImage');
    final png = calls.single.arguments as Uint8List;
    expect(png.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
    final header = ByteData.sublistView(png);
    final width = header.getUint32(16);
    final height = header.getUint32(20);
    expect(width, closeTo(1080, 1));
    expect(height, closeTo(size.height * width / size.width, 2));
    expect(height, greaterThan(600));
  });

  testWidgets('暗色窄螢幕大字保留長姓名、交付及非付款人找零，分享失敗仍可返回', (t) async {
    const name = '同學會餐飲組很長很長的測試名字';
    final meal = QuickMeal(
      id: 'test',
      createdAt: DateTime(2026),
      total: 219600,
      people: const {quickMealSelfId: '曉美', 'b': '阿明', 'c': name, 'd': '小安'},
      payments: const {quickMealSelfId: 60000, 'b': 160000},
      changeReceived: const {'c': 400},
    ).withPersonalExpenseRecorded(true);
    final calls = <MethodCall>[];
    _recordCalls(t, calls, fail: true);
    await _preview(t, meal, narrow: true);
    expect(find.text(name), findsOneWidget);
    expect(find.text(r'NT$549'), findsNWidgets(4));
    expect(find.text(r'交付 NT$600'), findsOneWidget);
    expect(find.text(r'交付 NT$1,600'), findsOneWidget);
    expect(find.text(r'拿到找零 NT$4'), findsOneWidget);
    expect(find.textContaining('支出'), findsNothing);
    expect(find.textContaining('銀行'), findsNothing);
    expect(find.textContaining('帳號'), findsNothing);
    for (final transfer in meal.transfers) {
      expect(
        find.text(
          '${meal.people[transfer.fromId]} → ${meal.people[transfer.toId]}',
        ),
        findsOneWidget,
      );
      expect(find.text(Money.format(transfer.amount)), findsWidgets);
    }
    await _share(t);
    expect(calls.single.method, 'shareImage');
    expect(find.textContaining('無法分享圖片'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('沿用原紀錄尾差份額，剛好付足時不產生轉帳', (t) async {
    final meal = QuickMeal.recorded(
      id: 'remainder',
      createdAt: DateTime(2026),
      total: 10000,
      people: const {'a': '小林', 'b': '小安', 'c': '小美'},
      shares: const {'a': 3333, 'b': 3333, 'c': 3334},
      payments: const {'a': 3333, 'b': 3333, 'c': 3334},
    );
    await _preview(t, meal);
    expect(find.text('本次無須轉帳'), findsOneWidget);
    expect(find.text(r'NT$33.33'), findsNWidgets(2));
    expect(find.text(r'NT$33.34'), findsOneWidget);
    expect(find.text(r'含 NT$0.01 尾差'), findsOneWidget);
    expect(find.textContaining('→'), findsNothing);
  });

  testWidgets('清單過長不分享裁切的圖片', (t) async {
    final meal = QuickMeal(
      id: 'long',
      createdAt: DateTime(2026),
      total: 900000,
      people: {for (var i = 0; i < 90; i++) '$i': '同學 $i'},
      payerId: '0',
    );
    final calls = <MethodCall>[];
    _recordCalls(t, calls);
    await _preview(t, meal);
    await _share(t);
    expect(calls, isEmpty);
    expect(find.textContaining('請返回改分享完整文字'), findsOneWidget);
  });

  test('Android 圖片分享限定私人快取子目錄與單一 URI 的暫時讀取權限', () {
    const root = 'android/app/src/main';
    final manifest = File('$root/AndroidManifest.xml').readAsStringSync();
    final paths = File('$root/res/xml/meal_image_paths.xml').readAsStringSync();
    final bridge = File(
      '$root/kotlin/com/example/split_together/MealImageShare.kt',
    ).readAsStringSync();
    expect(
      manifest,
      contains(r'android:authorities="${applicationId}.meal-images"'),
    );
    expect(manifest, contains('android:exported="false"'));
    expect(manifest, contains('android:grantUriPermissions="true"'));
    expect(manifest, contains('@xml/meal_image_paths'));
    expect(RegExp(r'<[\w-]+-path\b').allMatches(paths), hasLength(1));
    expect(paths, contains('<cache-path name="meals" path="meal-images/"'));
    expect(bridge, contains('Intent.createChooser'));
    expect(bridge, contains('Intent.EXTRA_STREAM'));
    expect(bridge, contains('FLAG_GRANT_READ_URI_PERMISSION'));
    expect(bridge, isNot(contains('FLAG_GRANT_WRITE_URI_PERMISSION')));
    expect(bridge, isNot(contains('FLAG_GRANT_PERSISTABLE_URI_PERMISSION')));
    expect(bridge, isNot(contains('packageManager')));
  });
}
