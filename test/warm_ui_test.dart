import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:split_together/app.dart';
import 'package:split_together/data/memory_repository.dart';
import 'package:split_together/domain.dart';
import 'package:split_together/warm_ui.dart';

List<String> _captureHaptics(WidgetTester tester) {
  final calls = <String>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'HapticFeedback.vibrate') {
      calls.add(call.arguments as String);
    }
    return null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  return calls;
}

class _Retry extends MemorySplitRepository {
  bool fail = true;
  @override
  Future<void> saveQuickMeal(QuickMeal meal) {
    if (fail) throw StateError('模擬寫入失敗');
    return super.saveQuickMeal(meal);
  }
}

void main() {
  testWidgets('選取分頁只在切換時震動，切換期間沒有兩份舊按鈕或報讀', (t) async {
    final feedback = _captureHaptics(t);
    await t.pumpWidget(SplitTogetherApp(repository: MemorySplitRepository()));
    await t.pumpAndSettle();
    expect(find.byType(WarmPanel), findsOneWidget);
    await t.tap(find.text('聚餐'));
    await t.pumpAndSettle();
    expect(feedback, isEmpty);
    await t.tap(find.text('群組'));
    await t.pump();
    expect(find.text('新增消費'), findsOneWidget);
    expect(find.text('開始聚餐分帳'), findsNothing);
    expect(feedback, ['HapticFeedbackType.selectionClick']);
    await t.pump(const Duration(milliseconds: 70));
    final opacity = find
        .descendant(
          of: find.byType(WarmReveal).first,
          matching: find.byType(Opacity),
        )
        .first;
    expect(t.widget<Opacity>(opacity).opacity, lessThan(1));
    await t.tap(find.text('設定'));
    await t.pumpAndSettle();
    expect(find.text('新增消費'), findsNothing);
    expect(find.text('常用朋友'), findsOneWidget);
    expect(feedback.length, 2);
  });

  for (final reduced in [true, false]) {
    testWidgets('停用動效時直接顯示新分頁及按鈕，reduceMotion = $reduced', (t) async {
      t.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(
            reduceMotion: reduced,
            disableAnimations: !reduced,
          );
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await t.pumpWidget(SplitTogetherApp(repository: MemorySplitRepository()));
      await t.pumpAndSettle();
      final button = find.widgetWithText(FilledButton, '開始聚餐分帳');
      final scale = find
          .descendant(of: button, matching: find.byType(AnimatedScale))
          .first;
      expect(t.widget<AnimatedScale>(scale).duration, Duration.zero);
      await t.tap(find.text('我的支出'));
      await t.pump();
      expect(
        t.widget<NavigationBar>(find.byType(NavigationBar)).animationDuration,
        Duration.zero,
      );
      final opacity = find
          .descendant(
            of: find.byType(WarmReveal).first,
            matching: find.byType(Opacity),
          )
          .first;
      expect(t.widget<Opacity>(opacity).opacity, 1);
      expect(find.text('當月支出明細'), findsOneWidget);
      await t.pumpAndSettle();
    });
  }

  testWidgets('按住縮放、放開復原；寫入失敗不報成功，重試後只回饋一次', (t) async {
    final repo = _Retry();
    final friend = await repo.createFriend('測試朋友');
    final feedback = _captureHaptics(t);
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 1450);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    await t.pumpWidget(SplitTogetherApp(repository: repo));
    await t.pumpAndSettle();
    final button = find.widgetWithText(FilledButton, '開始聚餐分帳');
    final scale = find
        .descendant(of: button, matching: find.byType(AnimatedScale))
        .first;
    final gesture = await t.startGesture(t.getCenter(button));
    await t.pump(const Duration(milliseconds: 150));
    expect(t.widget<AnimatedScale>(scale).scale, lessThan(1));
    await gesture.cancel();
    await t.pumpAndSettle();
    expect(t.widget<AnimatedScale>(scale).scale, 1);
    await t.tap(button);
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('meal-amount')), '600');
    for (final key in [
      'meal-attendee-$quickMealSelfId',
      'meal-attendee-$friend',
      'meal-payer-$friend',
      'meal-save',
    ]) {
      await t.tap(find.byKey(ValueKey(key)));
      await t.pumpAndSettle();
    }
    const saved = 'HapticFeedbackType.lightImpact';
    expect(feedback, isNot(contains(saved)));
    expect((await repo.load()).quickMeals, isEmpty);
    repo.fail = false;
    await t.tap(find.text('再試一次'));
    await t.pumpAndSettle();
    expect(feedback.where((f) => f == saved), hasLength(1));
    expect((await repo.load()).quickMeals.single.selfShare, 30000);
    expect(find.text('已儲存'), findsOneWidget);
    expect(find.byType(TableAvatar), findsWidgets);
  });
}
