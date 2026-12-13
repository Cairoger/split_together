import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:material_ui/material_ui.dart';

import '../domain.dart';
import '../meal_share.dart';
import '../ui.dart';
import '../warm_ui.dart';

/// 只擷取預覽卡，不擷取結果頁、收款資訊、記帳狀態或系統介面。
class MealImageScreen extends StatefulWidget {
  const MealImageScreen({super.key, required this.meal});

  final QuickMeal meal;

  @override
  State<MealImageScreen> createState() => _MealImageScreenState();
}

class _MealImageScreenState extends State<MealImageScreen> {
  final _poster = GlobalKey();
  bool _sharing = false;
  String? _error;

  Future<void> _share() async {
    if (_sharing) return;
    setState(() {
      _sharing = true;
      _error = null;
    });
    try {
      // 等待卡內實際使用的插畫及頭像載入，避免第一次分享漏圖。
      final images = <ImageProvider>{};
      void collect(Element element) {
        if (element.widget case Image(:final image)) images.add(image);
        element.visitChildren(collect);
      }

      _poster.currentContext!.visitChildElements(collect);
      await Future.wait(images.map((image) => precacheImage(image, context)));
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;

      final card =
          _poster.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      // 限制完整畫布的最長邊，長清單等比例縮小，絕不只輸出螢幕內的幾列。
      final scale = math.min(1080 / card.size.width, 4096 / card.size.height);
      if (scale < 1) {
        setState(() => _error = '這餐的清單太長，請返回改分享完整文字。');
        return;
      }
      final image = await card.toImage(pixelRatio: scale);
      final ByteData? bytes;
      try {
        bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      } finally {
        image.dispose();
      }
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      if (bytes == null) throw StateError('圖片編碼失敗');
      await shareMealImage(Uint8List.sublistView(bytes));
    } catch (_) {
      if (mounted) {
        setState(() => _error = '無法分享圖片，請再試一次或返回分享文字清單。');
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('預覽分帳圖片')),
    body: SafeArea(
      child: SingleChildScrollView(
        padding: LedgerStyle.pagePadding,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('圖片包含出席者姓名和分帳金額，請確認後再分享。'),
                const SizedBox(height: 12),
                RepaintBoundary(
                  key: _poster,
                  child: _MealPoster(meal: widget.meal),
                ),
                const SizedBox(height: 16),
                if (_error != null)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                FilledButton.icon(
                  onPressed: _sharing ? null : _share,
                  icon: const Icon(Icons.ios_share_rounded),
                  label: Text(_sharing ? '準備圖片中…' : '分享圖片'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _MealPoster extends StatelessWidget {
  const _MealPoster({required this.meal});
  final QuickMeal meal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final base = meal.total ~/ meal.people.length;
    return ColoredBox(
      color: colors.surface,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            WarmPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text('聚餐分帳', style: theme.textTheme.titleLarge),
                      ),
                      const TableArt(
                        TablePicture.hotpot,
                        width: 72,
                        height: 52,
                      ),
                    ],
                  ),
                  Text(
                    '${shortDate(meal.mealDate)} · ${meal.people.length} 人平分',
                  ),
                  const SizedBox(height: 6),
                  LedgerAmount(Money.format(meal.total), prominent: true),
                ],
              ),
            ),
            const SectionTitle('建議轉帳'),
            if (meal.transfers.isEmpty) const Text('本次無須轉帳'),
            for (final t in meal.transfers)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    Text(
                      '${meal.people[t.fromId]} → ${meal.people[t.toId]}',
                      style: theme.textTheme.titleMedium,
                    ),
                    LedgerAmount(Money.format(t.amount), color: colors.primary),
                  ],
                ),
              ),
            const SectionTitle('每人分攤'),
            for (final entry in meal.people.entries) ...[
              const Divider(),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TableAvatar(id: entry.key, size: 34),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          spacing: 8,
                          children: [
                            Text(
                              entry.value,
                              style: theme.textTheme.titleMedium,
                            ),
                            LedgerAmount(Money.format(meal.shares[entry.key]!)),
                          ],
                        ),
                        if (meal.shares[entry.key]! > base)
                          const Text(r'含 NT$0.01 尾差'),
                        if (meal.payments[entry.key] case final paid?)
                          LedgerAmount.detail('交付 ${Money.format(paid)}'),
                        if (meal.changeReceived[entry.key] case final change?)
                          LedgerAmount.detail('拿到找零 ${Money.format(change)}'),
                      ],
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            Text(
              appName,
              textAlign: TextAlign.center,
              style: theme.textTheme.labelLarge?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
