import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:split_together/app.dart';
import 'package:split_together/app_theme.dart';
import 'package:split_together/data/memory_repository.dart';
import 'package:split_together/domain.dart';

double contrast(Color a, Color b) {
  final first = a.computeLuminance();
  final second = b.computeLuminance();
  return first > second
      ? (first + .05) / (second + .05)
      : (second + .05) / (first + .05);
}

void main() {
  test('明暗主題的主要操作、選取及錯誤文字都有可讀對比', () {
    expect(lightTheme.colorScheme.primary, const Color(0xFF145A42));
    for (final theme in [lightTheme, darkTheme]) {
      final c = theme.colorScheme;
      final fields = theme.inputDecorationTheme;
      expect(fields.focusedBorder!.borderSide.width, greaterThanOrEqualTo(2));
      expect(fields.focusedErrorBorder!.borderSide.color, c.error);
      expect(
        fields.focusedErrorBorder!.borderSide.width,
        greaterThan(fields.errorBorder!.borderSide.width),
      );
      for (final style in [
        theme.filledButtonTheme.style!,
        theme.outlinedButtonTheme.style!,
        theme.textButtonTheme.style!,
      ]) {
        final focus = style.side!.resolve({WidgetState.focused})!;
        expect(focus.width, greaterThanOrEqualTo(2));
        expect(contrast(focus.color, c.surface), greaterThanOrEqualTo(3));
      }
      for (final (a, b) in [
        (c.onPrimary, c.primary),
        (c.onPrimaryContainer, c.primaryContainer),
        (c.onSurface, c.surface),
        (c.onSurfaceVariant, theme.scaffoldBackgroundColor),
        (c.error, c.surface),
      ]) {
        expect(contrast(a, b), greaterThanOrEqualTo(4.5));
      }
    }
  });

  for (final appearance in AppAppearance.values) {
    testWidgets('320 × 540 大字級可用觸控及語意操作首頁、設定與朋友搜尋（${appearance.name}）', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 540);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(tester.view.resetViewInsets);
      final repo = MemorySplitRepository();
      await repo.setAppearance(appearance);
      await repo.createFriend('阿明與聚餐時使用的很長很長的暱稱');
      await tester.pumpWidget(SplitTogetherApp(repository: repo));
      await tester.pumpAndSettle();
      final start = find.widgetWithText(FilledButton, '開始聚餐分帳');
      expect(tester.getSemantics(start).label, contains('開始聚餐分帳'));
      expect(tester.getSize(start).height, greaterThanOrEqualTo(48));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await tester.tap(find.text('設定'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('常用朋友'));
      await tester.pumpAndSettle();
      final search = find.widgetWithText(TextField, '搜尋朋友');
      await tester.tap(search);
      await tester.enterText(search, '不存在的姓名');
      tester.view.viewInsets = const FakeViewPadding(bottom: 208);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
      final noMatch = find.text('沒有符合的朋友');
      await tester.ensureVisible(noMatch);
      await tester.pumpAndSettle();
      expect(noMatch, findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('沒有符合的朋友')), findsWidgets);
      tester.view.resetViewInsets();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('朋友與轉帳'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }
}
