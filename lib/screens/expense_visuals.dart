import 'package:material_ui/material_ui.dart';

import '../domain.dart';
import '../ui.dart';
import '../warm_ui.dart';

/// 連結到常用朋友的群組成員，沿用他在聚餐裡的頭像。
class MemberPortrait extends StatelessWidget {
  const MemberPortrait(this.member, {super.key, this.size = 40});

  final Member member;
  final double size;

  @override
  Widget build(BuildContext context) => TableAvatar(
    id: member.isSelf ? quickMealSelfId : member.friendId ?? member.id,
    size: size,
  );
}

/// 群組、消費、還款使用相同的摘要層級。窄螢幕和長金額優先讓文字完整呈現。
class GroupAmountPanel extends StatelessWidget {
  const GroupAmountPanel({
    super.key,
    required this.title,
    required this.amount,
    required this.art,
    required this.details,
  });

  final String title, amount;
  final TablePicture art;
  final List<Widget> details;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return WarmPanel(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final showArt =
                  constraints.maxWidth >= 300 &&
                  MediaQuery.textScalerOf(context).scale(16) <= 19 &&
                  amount.length <= 11;
              return Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: theme.textTheme.titleMedium),
                        const SizedBox(height: 4),
                        LedgerAmount(amount, prominent: true),
                      ],
                    ),
                  ),
                  if (showArt) TableArt(art, width: 94, height: 72),
                ],
              );
            },
          ),
          if (details.isNotEmpty) ...[const SizedBox(height: 8), ...details],
        ],
      ),
    );
  }
}

/// 固定圖示槽寬，選取後不會擠動下一個選項。
class ChoiceMark extends StatelessWidget {
  const ChoiceMark({super.key, required this.selected, required this.icon});

  final bool selected;
  final IconData icon;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: AnimatedSwitcher(
      duration: WarmMotion.reduced(context)
          ? Duration.zero
          : const Duration(milliseconds: 160),
      switchInCurve: Curves.easeOutCubic,
      transitionBuilder: (child, animation) =>
          ScaleTransition(scale: animation, child: child),
      child: Icon(
        selected ? Icons.check_circle_rounded : icon,
        key: ValueKey(selected),
        color: selected ? Theme.of(context).colorScheme.primary : null,
        size: 18,
      ),
    ),
  );
}
