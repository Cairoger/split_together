import 'package:material_ui/material_ui.dart';

import '../domain.dart';
import '../state.dart';
import '../ui.dart';
import '../warm_ui.dart';

Future<void> pickAvatar(BuildContext context, String personId, String name) =>
    openPage<void>(
      context,
      _AvatarPicker(
        personId: personId,
        name: name,
        initial: AppScope.of(context).data.avatars[personId],
      ),
    );

const _portraits = [
  '綠衣短髮',
  '圓框眼鏡',
  '高馬尾',
  '藍色棒球帽',
  '紫衣短髮',
  '黃色上衣小鬍子',
  '長髮眼鏡',
  '丸子頭',
  '小花髮夾',
  '紅色帽T',
  '雙辮子',
  '條紋衫墨鏡',
  '銀髮眼鏡',
  '銀色鬍子',
  '粉橘頭巾',
  '橘衣短捲髮',
  '夏日草帽',
  '金髮帽T',
  '捲髮金耳環',
  '紅色毛帽',
  '紫色捲髮',
  '灰衣大鬍子',
  '蝴蝶結髮帶',
  '藍色領帶',
];

class _AvatarPicker extends StatefulWidget {
  const _AvatarPicker({
    required this.personId,
    required this.name,
    required this.initial,
  });
  final String personId, name;
  final AvatarChoice? initial;

  @override
  State<_AvatarPicker> createState() => _AvatarPickerState();
}

class _AvatarPickerState extends State<_AvatarPicker> {
  late final int _default = TableAvatar.defaultPortrait(widget.personId);
  late int _portrait = widget.initial?.portrait ?? _default;
  late int _color = widget.initial?.color ?? 0;
  bool _saving = false;

  bool get _isDefault => _portrait == _default && _color == 0;
  bool get _changed =>
      _portrait != (widget.initial?.portrait ?? _default) ||
      _color != (widget.initial?.color ?? 0);

  void _select(int portrait, int color) {
    if (_saving || (portrait == _portrait && color == _color)) return;
    WarmMotion.select();
    setState(() {
      _portrait = portrait;
      _color = color;
    });
  }

  Future<void> _save() async {
    if (_saving || !_changed) return;
    setState(() => _saving = true);
    final choice = _isDefault ? null : AvatarChoice(_portrait, _color);
    try {
      await AppScope.of(context)
          .change((repo) => repo.setAvatar(widget.personId, choice));
      if (!mounted) return;
      WarmMotion.success();
      Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(errorMessage(error))));
    }
  }

  @override
  Widget build(BuildContext context) {
    const backgrounds = AvatarPortrait.backgrounds;
    final theme = Theme.of(context);
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('自訂頭像'),
          actions: [
            TextButton(
              onPressed: _saving || !_changed ? null : _save,
              child: Text(_saving ? '儲存中' : '儲存'),
            ),
          ],
        ),
        body: PageBody(
          children: [
            WarmPanel(
              child: Row(
                children: [
                  WarmReveal(
                    token: (_portrait, _color),
                    child: AvatarPortrait(
                      key: const ValueKey('avatar-preview'),
                      portrait: _portrait,
                      color: _color,
                      size: 78,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.name, style: theme.textTheme.titleMedium),
                        const SizedBox(height: 4),
                        Text(
                          '${_portraits[_portrait]} · ${backgrounds[_color].$1}',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SectionTitle('背景色'),
            Wrap(
              alignment: WrapAlignment.spaceEvenly,
              children: [
                for (var i = 0; i < backgrounds.length; i++)
                  _Option(
                    key: ValueKey('avatar-color-$i'),
                    label: backgrounds[i].$1,
                    selected: _color == i,
                    onTap: _saving ? null : () => _select(_portrait, i),
                    child: CircleAvatar(
                      radius: 18,
                      backgroundColor: i == 0
                          ? theme.colorScheme.surfaceContainerHighest
                          : backgrounds[i].$2,
                      child: i == 0
                          ? Icon(
                              Icons.palette_outlined,
                              color: theme.colorScheme.onSurface,
                              size: 21,
                            )
                          : null,
                    ),
                  ),
              ],
            ),
            const SectionTitle('人物插畫'),
            Wrap(
              alignment: WrapAlignment.center,
              runSpacing: 8,
              spacing: 8,
              children: [
                for (var i = 0; i < _portraits.length; i++)
                  _Option(
                    key: ValueKey('avatar-portrait-$i'),
                    label: _portraits[i],
                    selected: _portrait == i,
                    onTap: _saving ? null : () => _select(i, _color),
                    child: AvatarPortrait(portrait: i, color: _color, size: 52),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextButton.icon(
              icon: const Icon(Icons.restore_rounded),
              label: const Text('恢復預設頭像'),
              onPressed: _saving || _isDefault
                  ? null
                  : () => _select(_default, 0),
            ),
          ],
        ),
      ),
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({
    super.key,
    required this.child,
    required this.selected,
    required this.label,
    required this.onTap,
  });
  final Widget child;
  final bool selected;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      enabled: onTap != null,
      selected: selected,
      label: label,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Stack(
          alignment: Alignment.bottomRight,
          children: [
            AnimatedContainer(
              duration: WarmMotion.reduced(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 140),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? colors.primary : Colors.transparent,
                  width: 2,
                ),
              ),
              padding: const EdgeInsets.all(4),
              child: child,
            ),
            if (selected)
              CircleAvatar(
                radius: 10,
                backgroundColor: colors.primary,
                child: Icon(
                  Icons.check_rounded,
                  size: 16,
                  color: colors.onPrimary,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
