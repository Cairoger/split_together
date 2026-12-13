import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:split_together/app.dart';
import 'package:split_together/app_theme.dart';
import 'package:split_together/data/memory_repository.dart';
import 'package:split_together/domain.dart';
import 'package:split_together/screens/avatar_picker.dart';
import 'package:split_together/screens/expense_visuals.dart';
import 'package:split_together/state.dart';
import 'package:split_together/warm_ui.dart';

Future<void> _tap(WidgetTester t, Finder target) async {
  if (target.evaluate().isEmpty) {
    await t.scrollUntilVisible(
      target,
      150,
      scrollable: find.byType(Scrollable).first,
    );
  }
  if (target.hitTestable().evaluate().isEmpty) {
    await t.ensureVisible(target);
    await t.pumpAndSettle();
  }
  await t.tap(target);
  await t.pumpAndSettle();
}

Finder _portrait(int index) => find.byKey(ValueKey('avatar-portrait-$index'));
Finder _color(int index) => find.byKey(ValueKey('avatar-color-$index'));

AvatarPortrait _image(WidgetTester t, String id) => t.widget<AvatarPortrait>(
  find
      .descendant(
        of: find.byWidgetPredicate((w) => w is TableAvatar && w.id == id),
        matching: find.byType(AvatarPortrait),
      )
      .first,
);

class _RetryRepository extends MemorySplitRepository {
  bool fail = true;
  @override
  Future<void> setAvatar(String personId, AvatarChoice? choice) {
    if (fail) throw const FormatException('測試頭像儲存失敗');
    return super.setAvatar(personId, choice);
  }
}

void main() {
  testWidgets('沒有帳本時仍按原本 ID 配圖，不需初始化設定', (t) async {
    await t.pumpWidget(
      const Row(
        textDirection: TextDirection.ltr,
        children: [
          TableAvatar(id: quickMealSelfId),
          TableAvatar(id: 'table'),
        ],
      ),
    );
    await t.pumpAndSettle();
    expect(_image(t, quickMealSelfId).portrait, 0);
    expect(_image(t, 'table').portrait, 2);
  });

  testWidgets('我的頭像可預覽 24 款插畫，取消、失敗不寫入，重試後可重開及重置', (t) async {
    final repo = _RetryRepository();
    await t.pumpWidget(SplitTogetherApp(repository: repo));
    await t.pumpAndSettle();
    await _tap(t, find.text('設定'));
    await _tap(t, find.text('我的頭像'));
    for (var i = 0; i < 24; i++) {
      expect(_portrait(i), findsOneWidget);
    }
    await _tap(t, _color(5));
    await _tap(t, _portrait(9));
    expect(find.text('紅色帽T · 薰衣草紫'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect((await repo.load()).avatars, isEmpty);
    await _tap(t, find.text('我的頭像'));
    await _tap(t, _color(2));
    await _tap(t, _portrait(17));
    await _tap(t, find.text('儲存'));
    expect(find.text('測試頭像儲存失敗'), findsOneWidget);
    expect((await repo.load()).avatars, isEmpty);
    repo.fail = false;
    await _tap(t, find.text('儲存'));
    final choice = (await repo.load()).avatars[quickMealSelfId]!;
    expect((choice.portrait, choice.color), (17, 2));
    await t.pumpWidget(const SizedBox.shrink());
    await t.pumpWidget(SplitTogetherApp(repository: repo));
    await t.pumpAndSettle();
    await _tap(t, find.text('設定'));
    expect(_image(t, quickMealSelfId).portrait, 17);
    expect(_image(t, quickMealSelfId).color, 2);
    await _tap(t, find.text('我的頭像'));
    await _tap(t, find.text('恢復預設頭像'));
    expect((await repo.load()).avatars, isNotEmpty);
    await _tap(t, find.text('儲存'));
    expect((await repo.load()).avatars, isEmpty);
    expect(_image(t, quickMealSelfId).portrait, 0);
  });

  testWidgets('同名朋友的頭像依 ID 各自保留，改名後仍同步顯示於新聚餐和群組', (t) async {
    final repo = MemorySplitRepository();
    final first = await repo.createFriend('小林');
    final second = await repo.createFriend('小林');
    await t.pumpWidget(SplitTogetherApp(repository: repo));
    await t.pumpAndSettle();
    await _tap(t, find.text('設定'));
    await _tap(t, find.text('常用朋友'));
    await _tap(t, find.byKey(ValueKey(first)));
    await _tap(t, find.text('自訂頭像'));
    await _tap(t, _portrait(11));
    await _tap(t, find.text('儲存'));
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(_image(t, first).portrait, 11);
    expect(_image(t, second).portrait, TableAvatar.defaultPortrait(second));
    final name = (await repo.load()).quickMealPeople[second]!;
    await _tap(t, find.byTooltip('$name的名單選項'));
    await _tap(t, find.text('自訂頭像'));
    expect(find.text(name), findsOneWidget);
    await _tap(t, _portrait(20));
    await _tap(t, find.text('儲存'));
    await repo.renameFriend(first, '小林同學');
    await t.pumpWidget(const SizedBox.shrink());
    await t.pumpWidget(SplitTogetherApp(repository: repo));
    await t.pumpAndSettle();
    await _tap(t, find.text('開始聚餐分帳'));
    expect(_image(t, first).portrait, 11);
    expect(_image(t, second).portrait, 20);
    expect(find.text('小林同學'), findsOneWidget);
    expect((await repo.load()).quickMeals, isEmpty);
    final c = AppController(repo);
    addTearDown(c.dispose);
    await c.initialize();
    await t.pumpWidget(
      AppScope(
        controller: c,
        child: MemberPortrait(
          Member(
            id: 'member',
            friendId: first,
            name: '小林',
            isSelf: false,
            isActive: true,
            createdAt: DateTime(2025),
          ),
        ),
      ),
    );
    expect(_image(t, first).portrait, 11);
  });

  testWidgets('深色 320×540、160% 與長姓名可操作，選項提供報讀標籤與勾選', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 540);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    t.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final c = AppController(MemorySplitRepository());
    addTearDown(c.dispose);
    await c.initialize();
    await t.pumpWidget(
      AppScope(
        controller: c,
        child: MaterialApp(
          theme: darkTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () =>
                      pickAvatar(context, quickMealSelfId, '小林同學超級長的測試姓名'),
                  child: const Text('開啟'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await _tap(t, find.text('開啟'));
    expect(t.getSize(_color(3)).shortestSide, greaterThanOrEqualTo(48));
    await _tap(t, _color(3));
    expect(find.bySemanticsLabel('草莓粉'), findsOneWidget);
    await _tap(t, _portrait(23));
    expect(find.bySemanticsLabel('藍色領帶'), findsOneWidget);
    expect(
      find.descendant(
        of: _portrait(23),
        matching: find.byIcon(Icons.check_rounded),
      ),
      findsOneWidget,
    );
    await _tap(t, find.text('儲存'));
    expect(c.data.avatars[quickMealSelfId]!.portrait, 23);
    expect(t.takeException(), isNull);
  });
}
