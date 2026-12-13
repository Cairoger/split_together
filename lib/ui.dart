import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';
import 'domain.dart';
import 'warm_ui.dart';

export 'app_theme.dart' show LedgerStyle;

export 'domain.dart' show shortDate;

const appName = 'SplitTogether';
const groupCategories = ['旅遊', '聚餐', '生活', '其他'];

Color balanceColor(ColorScheme colors, int amount) => switch (amount.sign) {
  1 => colors.primary,
  -1 => colors.error,
  _ => colors.onSurfaceVariant,
};

String balanceLabel(int value) => switch (value.compareTo(0)) {
  1 => '應收 +${Money.format(value)}',
  -1 => '應付 −${Money.format(-value)}',
  _ => '已結清 ${Money.format(0)}',
};

String errorMessage(Object e) {
  if (e is FormatException) return e.message;
  if (e is StateError) return e.message;
  if (e is ArgumentError) return e.message.toString();
  return '操作失敗，請確認裝置儲存空間後再試。（${e.runtimeType}）';
}

Future<bool> confirmAction(
  BuildContext context,
  String title,
  String message,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

Future<T?> openPage<T>(BuildContext context, Widget page) =>
    Navigator.of(context).push<T>(MaterialPageRoute<T>(builder: (_) => page));

IconData categoryIcon(String category) => switch (category) {
  '旅遊' => Icons.luggage_outlined,
  '聚餐' => Icons.restaurant_outlined,
  '生活' => Icons.cottage_outlined,
  _ => Icons.folder_outlined,
};

class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: ListView(
          padding: LedgerStyle.pagePadding,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: children,
        ),
      ),
    ),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 8),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: Theme.of(context).textTheme.titleMedium
            ?.copyWith(fontWeight: FontWeight.w700, fontSize: 18),
      ),
    ),
  );
}

class LedgerAmount extends StatelessWidget {
  const LedgerAmount(this.text, {super.key, this.prominent = false, this.color})
    : _detail = false;
  const LedgerAmount.detail(this.text, {super.key, this.color})
    : prominent = false,
      _detail = true;
  final bool _detail;
  final String text;
  final bool prominent;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final typography = Theme.of(context).textTheme;
    final style = prominent
        ? typography.headlineMedium
        : _detail
        ? typography.bodyMedium
        : typography.titleMedium;
    return Text(
      text,
      style: style?.copyWith(
        fontWeight: _detail ? FontWeight.w500 : FontWeight.w700,
        fontFeatures: const [FontFeature.tabularFigures()],
        color: color,
      ),
    );
  }
}

class EmptyCard extends StatelessWidget {
  const EmptyCard(
    this.icon,
    this.title,
    this.message, {
    super.key,
    this.action,
  });
  final IconData icon;
  final String title, message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: Column(
        children: [
          ExcludeSemantics(
            child: switch (icon) {
              Icons.restaurant_outlined => const TableArt(
                TablePicture.hotpot,
                width: 108,
                height: 76,
              ),
              Icons.receipt_long_outlined => const TableArt(
                TablePicture.purse,
                width: 96,
                height: 76,
              ),
              Icons.contacts_outlined ||
              Icons.folder_open_outlined => const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AvatarPortrait(portrait: 0, size: 52),
                  SizedBox(width: 4),
                  AvatarPortrait(portrait: 2, size: 52),
                ],
              ),
              _ => TableIcon(icon, accent: icon == Icons.error_outline),
            },
          ),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          if (action != null)
            Padding(padding: const EdgeInsets.only(top: 12), child: action),
        ],
      ),
    ),
  );
}
