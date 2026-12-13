import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'domain.dart' show quickMealSelfId;
import 'state.dart';

enum TablePicture { hotpot, purse, coins, toast, ramen, book }

TablePicture mealPicture(String title) {
  if (title.contains('麵')) return TablePicture.ramen;
  if (['早餐', '早午餐', '吐司', '三明治'].any(title.contains)) {
    return TablePicture.toast;
  }
  return TablePicture.hotpot;
}

class TableArt extends StatelessWidget {
  const TableArt(this.picture, {super.key, this.width, this.height});

  final TablePicture picture;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/table/${picture.name}.png',
    width: width,
    height: height,
    fit: BoxFit.contain,
    excludeFromSemantics: true,
  );
}

/// Decorative only. Names, roles and ID comparisons always come from the ledger.
class TableAvatar extends StatelessWidget {
  const TableAvatar({
    super.key,
    required this.id,
    this.size = 40,
    this.useCustomAvatars = true,
  });
  final String id;
  final double size;
  final bool useCustomAvatars;

  // 保留原有預設圖示的對應方式，增加插畫不會改動既有朋友的長相。
  static int defaultPortrait(String id) => id == quickMealSelfId
      ? 0
      : 1 + id.codeUnits.fold<int>(0, (hash, unit) => (hash * 31 + unit) % 7);

  @override
  Widget build(BuildContext context) {
    final app = useCustomAvatars
        ? context.dependOnInheritedWidgetOfExactType<AppScope>()?.notifier
        : null;
    final choice = app != null && app.ready ? app.data.avatars[id] : null;
    return AvatarPortrait(
      portrait: choice?.portrait ?? defaultPortrait(id),
      color: choice?.color ?? 0,
      size: size,
    );
  }
}

/// 純圖像，用於預覽與示意。頭像的編號及顏色索引須保持穩定。
class AvatarPortrait extends StatelessWidget {
  const AvatarPortrait({
    super.key,
    required this.portrait,
    this.color = 0,
    this.size = 40,
  });

  final int portrait, color;
  final double size;

  static const backgrounds = [
    ('原色', Colors.transparent),
    ('薄荷綠', Color(0xFF8BE1BD)),
    ('杏桃橙', Color(0xFFFFBB71)),
    ('草莓粉', Color(0xFFFF9FB7)),
    ('天空藍', Color(0xFF91CAFF)),
    ('薰衣草紫', Color(0xFFCBABFA)),
  ];

  @override
  Widget build(BuildContext context) {
    // 舊圖已有滿版圓底，選色時留出彩色外圈。新圖是透明去背插畫。
    final original = portrait < 8;
    final face = Image.asset(
      'assets/table/person$portrait.png',
      width: size,
      height: size,
      fit: original ? BoxFit.cover : BoxFit.contain,
      excludeFromSemantics: true,
    );
    if (original && color == 0) return ClipOval(child: face);
    final background = color == 0
        ? Color.lerp(Colors.white, backgrounds[1 + portrait % 5].$2, .55)!
        : backgrounds[color].$2;
    return ClipOval(
      child: ColoredBox(
        color: background,
        child: SizedBox.square(
          dimension: size,
          child: Padding(
            padding: original
                ? EdgeInsets.all(size * .1)
                : EdgeInsets.only(top: size * .08),
            child: original ? ClipOval(child: face) : face,
          ),
        ),
      ),
    );
  }
}

class TableIcon extends StatelessWidget {
  const TableIcon(this.icon, {super.key, this.accent = false});
  final IconData icon;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: accent ? colors.tertiaryContainer : colors.primaryContainer,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Padding(
        padding: const EdgeInsets.all(9),
        child: Icon(
          icon,
          size: 22,
          color: accent
              ? colors.onTertiaryContainer
              : colors.onPrimaryContainer,
        ),
      ),
    );
  }
}

class WarmPanel extends StatelessWidget {
  const WarmPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: const Alignment(1, .45),
          colors: dark
              ? const [Color(0xFF1B4236), Color(0xFF253D31), Color(0xFF443923)]
              : const [Color(0xFFDDF5E9), Color(0xFFF2F4DE), Color(0xFFFFEFBF)],
        ),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

abstract final class WarmMotion {
  static bool reduced(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context) ||
      MediaQuery.reduceMotionOf(context);

  static void select() => HapticFeedback.selectionClick();
  static void success() => HapticFeedback.lightImpact();
}

/// Replays on a meaningful change only. There is always just one live child,
/// including while the previous selection is being replaced.
class WarmReveal extends StatefulWidget {
  const WarmReveal({
    super.key,
    required this.token,
    required this.child,
    this.offset = const Offset(0, 6),
  });
  final Offset offset;
  final Object? token;
  final Widget child;
  @override
  State<WarmReveal> createState() => _WarmRevealState();
}

class _WarmRevealState extends State<WarmReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController controller = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 210),
  );
  @override
  void didUpdateWidget(WarmReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.token != widget.token && !WarmMotion.reduced(context)) {
      controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = WarmMotion.reduced(context);
    return AnimatedBuilder(
      animation: controller,
      child: widget.child,
      builder: (context, child) {
        final progress = reduced
            ? 1.0
            : Curves.easeOutCubic.transform(controller.value);
        return Opacity(
          opacity: .42 + .58 * progress,
          child: Transform.translate(
            offset: widget.offset * (1 - progress),
            child: child,
          ),
        );
      },
    );
  }
}
