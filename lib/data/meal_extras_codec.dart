import '../domain.dart';

typedef _Row = Map<String, Object?>;

/// 本機與備份共用同一份白名單，不序列化朋友物件、裝置偏好或收款帳號。
abstract final class MealExtrasCodec {
  static Map<String, Object?> encode(MealExtras extras) => {
    'avatars': {
      for (final e in extras.avatars.entries)
        e.key: {'portrait': e.value.portrait, 'color': e.value.color},
    },
    'presets': [
      for (final p in extras.presets)
        {'id': p.id, 'name': p.name, 'memberIds': p.memberIds},
    ],
    'marks': {
      for (final e in extras.marks.entries)
        e.key: [
          for (final m in e.value)
            {
              'fromId': m.fromId,
              'toId': m.toId,
              'amountMinor': m.amount,
              'fromName': m.fromName,
              'toName': m.toName,
            },
        ],
    },
  };

  static Never _invalid() => throw const FormatException('收付款標記、頭像或出席組合資料有誤。');
  static String _text(Object? value) =>
      value is String && value.trim().isNotEmpty ? value : _invalid();
  static _Row _map(Object? value) => value is _Row ? value : _invalid();
  static List<Object?> _list(Object? value) =>
      value is List<Object?> ? value : _invalid();

  static MealExtras decode(Object? value) {
    final data = _map(value);
    if (data.length != 3) _invalid();
    final avatars = <String, AvatarChoice>{};
    for (final e in _map(data['avatars']).entries) {
      final row = _map(e.value);
      if (row case {'portrait': int portrait, 'color': int color}
          when row.length == 2) {
        final choice = AvatarChoice(portrait, color);
        if (!choice.valid) _invalid();
        avatars[_text(e.key)] = choice;
      } else {
        _invalid();
      }
    }
    final presets = <MealPreset>[];
    final ids = <String>{};
    for (final value in _list(data['presets'])) {
      final row = _map(value);
      final id = _text(row['id']);
      final people = _list(row['memberIds']).map(_text).toList();
      if (row.length != 3 ||
          !ids.add(id) ||
          people.length < 2 ||
          people.toSet().length != people.length) {
        _invalid();
      }
      presets.add(
        MealPreset(id: id, name: _text(row['name']), memberIds: people),
      );
    }

    final marks = <String, List<MealTransferMark>>{};
    for (final e in _map(data['marks']).entries) {
      final seen = <MealTransferMark>{};
      for (final value in _list(e.value)) {
        final row = _map(value);
        final amount = row['amountMinor'];
        final from = _text(row['fromId']), to = _text(row['toId']);
        if (row.length != 5 ||
            from == to ||
            amount is! int ||
            amount <= 0 ||
            amount > Money.maxMinor ||
            !seen.add((
              fromId: from,
              toId: to,
              amount: amount,
              fromName: _text(row['fromName']),
              toName: _text(row['toName']),
            ))) {
          _invalid();
        }
      }
      if (seen.isEmpty) _invalid();
      marks[_text(e.key)] = seen.toList();
    }
    return MealExtras(avatars: avatars, presets: presets, marks: marks);
  }

  static MealExtras decodeBackup(
    Object? value,
    Set<String> friendIds,
    List<QuickMeal> meals,
  ) {
    final extras = decode(value);
    bool known(String id) => id == quickMealSelfId || friendIds.contains(id);
    if (!extras.avatars.keys.every(known) ||
        extras.presets.any((p) => !p.memberIds.every(known))) {
      _invalid();
    }
    final byId = {for (final m in meals) m.id: m};
    for (final e in extras.marks.entries) {
      final meal = byId[e.key];
      if (meal == null) _invalid();
      // 編輯後的舊標記可含已移出的朋友或當餐原有的臨時參與者。
      bool related(String id) => known(id) || !meal.needsSavedFriend(id);
      if (e.value.any((m) => !related(m.fromId) || !related(m.toId))) {
        _invalid();
      }
    }
    return extras;
  }
}
