import 'package:material_ui/material_ui.dart';

import '../domain.dart';
import '../state.dart';
import '../ui.dart';
import '../warm_ui.dart';

enum _PresetAction { edit, delete }

class MealPresetsScreen extends StatelessWidget {
  const MealPresetsScreen({super.key, required this.attendees});

  final List<String> attendees;

  Future<void> _edit(BuildContext context, [MealPreset? preset]) async {
    final people = AppScope.of(context).data.quickMealPeople;
    final ids = preset?.memberIds ?? attendees;
    await openPage<void>(
      context,
      _PresetEditor(
        preset: preset,
        selected: ids.where(people.containsKey).toSet(),
      ),
    );
  }

  Future<void> _delete(BuildContext context, MealPreset preset) async {
    final controller = AppScope.of(context);
    final confirmed = await confirmAction(
      context,
      '刪除組合？',
      '只會移除「${preset.name}」這份名單，已選出席者、常用朋友和聚餐紀錄都會保留。',
      '刪除組合',
    );
    if (!confirmed || !context.mounted) return;
    try {
      await controller.change((repo) => repo.deleteMealPreset(preset.id));
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorMessage(error))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context).data;
    final people = data.quickMealPeople;
    final presets = data.mealPresets;
    final create = FilledButton.icon(
      onPressed: () => _edit(context),
      icon: const Icon(Icons.add),
      label: const Text('新增組合'),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('常用聚餐組合')),
      body: PageBody(
        children: [
          if (presets.isEmpty)
            EmptyCard(
              Icons.contacts_outlined,
              '把常一起吃飯的人存成一組',
              '下次可一鍵加入出席者，再依當天情況增減。只會儲存本人與常用朋友，不含臨時朋友、付款或找零。',
              action: create,
            )
          else ...[
            const Text('點選組合加入這餐。保留已選的人，不會帶入付款或找零。'),
            const SizedBox(height: 12),
            for (final preset in presets) _row(context, preset, people),
            const SizedBox(height: 12),
            create,
          ],
        ],
      ),
    );
  }

  Widget _row(
    BuildContext context,
    MealPreset preset,
    Map<String, String> people,
  ) {
    final names = [
      for (final id in preset.memberIds)
        if (people.containsKey(id)) people[id]!,
    ];
    final skipped = preset.memberIds.length - names.length;
    return Card(
      child: ListTile(
        key: ValueKey('preset-${preset.id}'),
        title: Text(preset.name),
        subtitle: Text(
          [
            if (names.isNotEmpty) '${names.length} 人 · ${names.join('、')}',
            if (skipped > 0) '略過 $skipped 位已移出的朋友。',
            if (names.length < 2) '可用人數不足 2 人，請先編輯組合。',
          ].join('\n'),
        ),
        onTap: names.length < 2 ? null : () => Navigator.pop(context, preset),
        trailing: PopupMenuButton<_PresetAction>(
          tooltip: '${preset.name}的組合選項',
          itemBuilder: (_) => const [
            PopupMenuItem(value: _PresetAction.edit, child: Text('編輯組合')),
            PopupMenuItem(value: _PresetAction.delete, child: Text('刪除組合')),
          ],
          onSelected: (action) => switch (action) {
            _PresetAction.edit => _edit(context, preset),
            _PresetAction.delete => _delete(context, preset),
          },
        ),
      ),
    );
  }
}

class _PresetEditor extends StatefulWidget {
  const _PresetEditor({required this.preset, required this.selected});
  final MealPreset? preset;
  final Set<String> selected;

  @override
  State<_PresetEditor> createState() => _PresetEditorState();
}

class _PresetEditorState extends State<_PresetEditor> {
  late final _name = TextEditingController(text: widget.preset?.name);
  late final _members = {...widget.selected};
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final controller = AppScope.of(context);
    setState(() => _saving = true);
    try {
      await controller.change(
        (repo) => repo.saveMealPreset(
          id: widget.preset?.id,
          name: _name.text.trim(),
          memberIds: _members.toList(),
        ),
      );
      if (!mounted) return;
      WarmMotion.success();
      Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = errorMessage(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final people = AppScope.of(context).data.quickMealPeople;
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(title: Text(widget.preset == null ? '新增組合' : '編輯組合')),
        body: PageBody(
          children: [
            TextField(
              controller: _name,
              readOnly: _saving,
              onChanged: (_) => setState(() => _error = null),
              decoration: const InputDecoration(
                labelText: '組合名稱',
                hintText: '例如：週五午餐',
              ),
            ),
            SectionTitle('組合成員 · 已選 ${_members.length} 人'),
            Text(
              people.length < 2
                  ? '請先回到這餐新增常用朋友。'
                  : '至少選 2 人。只儲存這份名單，不會更動這餐的出席者。',
            ),
            for (final person in people.entries)
              CheckboxListTile(
                key: ValueKey('preset-member-${person.key}'),
                value: _members.contains(person.key),
                secondary: TableAvatar(id: person.key),
                title: Text(
                  person.key == quickMealSelfId
                      ? '${person.value}（本人）'
                      : person.value,
                ),
                onChanged: _saving
                    ? null
                    : (checked) {
                        WarmMotion.select();
                        setState(() {
                          _error = null;
                          if (checked == true) {
                            _members.add(person.key);
                          } else {
                            _members.remove(person.key);
                          }
                        });
                      },
              ),
            if (_error != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed:
                  _saving || _name.text.trim().isEmpty || _members.length < 2
                  ? null
                  : _save,
              child: Text(_saving ? '儲存中…' : '儲存組合'),
            ),
          ],
        ),
      ),
    );
  }
}
