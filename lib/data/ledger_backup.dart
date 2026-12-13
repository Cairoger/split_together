import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../domain.dart';
import 'meal_extras_codec.dart';

typedef _Row = Map<String, Object?>;

/// 備份的金額單位為新台幣分。資料欄位刻意獨立於 SQLite 和裝置設定。
final class LedgerBackup {
  LedgerBackup._(this.data, this.createdAt);

  factory LedgerBackup.fromData(AppData data, DateTime createdAt) {
    final version = _versionFor(data);
    return LedgerBackup._(
      _readData(_writeData(data, version), version),
      createdAt.toUtc(),
    );
  }

  static const maxBytes = 32 * 1024 * 1024;
  static const _format = 'SplitTogether-Ledger';
  static const _latestVersion = 5;

  // 沒有新版欄位的帳本仍可匯給支援格式 3 的裝置。
  static int _versionFor(AppData data) => !data.mealExtras.isEmpty
      ? 5
      : data.quickMeals.any(
              (m) => m.explicitMealDate != null || m.title.isNotEmpty,
            ) ||
            data.groups.any(
              (g) => g.expenses.any(
                (e) => e.method == SplitMethod.equal && e.inputs.isNotEmpty,
              ),
            )
      ? 4
      : 3;
  final AppData data;
  final DateTime createdAt;

  Future<Uint8List> encode() async {
    final version = _versionFor(data);
    final content = _content(version, createdAt, _writeData(data, version));
    final bytes = utf8.encode(
      jsonEncode({...content, 'sha256': await _checksum(content)}),
    );
    if (bytes.length > maxBytes) {
      throw const FormatException('帳本已超過單一備份的大小上限（32 MB）。');
    }
    return bytes;
  }

  static Future<LedgerBackup> decode(List<int> bytes) async {
    if (bytes.isEmpty || bytes.length > maxBytes) _invalid();
    Object? json;
    try {
      json = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      _invalid();
    }
    if (json is! _Row || json['format'] != _format) _invalid();
    final version = _integer(json['version']);
    if (version < 1 || version > _latestVersion) {
      throw const FormatException('這個備份格式版本尚未支援。請確認 App 版本。');
    }
    final row = _fields(json, 'format version createdAt data sha256');
    final date = _date(row['createdAt']);
    const baseFields = 'currency groups friends quickMeals';
    final data = _fields(
      row['data'],
      version >= 5 ? '$baseFields mealExtras' : baseFields,
    );
    if (row['sha256'] != await _checksum(_content(version, date, data))) {
      throw const FormatException('備份完整性檢查失敗，請選擇其他備份。');
    }
    return LedgerBackup._(_readData(data, version), date);
  }

  static _Row _content(int version, DateTime date, _Row data) => {
    'format': _format,
    'version': version,
    'createdAt': _iso(date),
    'data': data,
  };

  static Future<String> _checksum(_Row content) async {
    final digest = await Sha256().hash(utf8.encode(jsonEncode(content)));
    return digest.bytes.map((n) => n.toRadixString(16).padLeft(2, '0')).join();
  }
}

Never _invalid() => throw const FormatException('備份資料不完整或不符合帳本格式，請選擇其他備份。');

_Row _fields(Object? value, String names) {
  final keys = names.split(' ');
  if (value is! _Row ||
      value.length != keys.length ||
      !keys.every(value.containsKey)) {
    _invalid();
  }
  return value;
}

String _string(Object? value, {bool allowEmpty = false}) {
  if (value is! String || (!allowEmpty && value.trim().isEmpty)) _invalid();
  return value;
}

bool _flag(Object? value) => value is bool ? value : _invalid();

int _integer(Object? value) => value is int ? value : _invalid();

int _amount(Object? value) {
  final amount = _integer(value);
  if (amount <= 0 || amount > Money.maxMinor) _invalid();
  return amount;
}

String _iso(DateTime date) => date.toUtc().toIso8601String();

DateTime _date(Object? value) {
  if (value is! String || !value.endsWith('Z')) _invalid();
  final date = DateTime.tryParse(value);
  // DateTime.parse 會將不存在的日期進位；只接受本格式寫出的原始 UTC 日期。
  if (date == null || _iso(date) != value) _invalid();
  return date;
}

List<T> _list<T>(Object? value, T Function(Object?) read) {
  if (value is! List<Object?>) _invalid();
  return List.unmodifiable(value.map(read));
}

Map<String, T> _map<T>(Object? value, T Function(Object?) read) {
  if (value is! _Row) _invalid();
  return Map.unmodifiable({
    for (final e in value.entries) _string(e.key): read(e.value),
  });
}

String _unique(Object? value, Set<String> seen) {
  final id = _string(value);
  if (!seen.add(id)) _invalid();
  return id;
}

_Row _writeData(AppData data, int version) => {
  'currency': 'TWD',
  if (version >= 5) 'mealExtras': MealExtrasCodec.encode(data.mealExtras),
  'friends': [
    for (final f in data.friends)
      {'id': f.id, 'name': f.name, 'archived': f.isArchived},
  ],
  'groups': [for (final g in data.groups) _writeGroup(g)],
  'quickMeals': [
    for (final m in data.quickMeals)
      {
        'id': m.id,
        'createdAt': _iso(m.createdAt),
        if (version >= 4) ...{'mealDate': m.mealDateKey, 'title': m.title},
        'totalMinor': m.total,
        'payments': m.payments,
        'changeReceived': m.changeReceived,
        'people': m.people,
        'shares': m.shares,
        'recordedAsPersonalExpense': m.recordedAsPersonalExpense,
      },
  ],
};

_Row _writeGroup(Ledger g) => {
  'id': g.id,
  'name': g.name,
  'category': g.category,
  'archived': g.archived,
  'createdAt': _iso(g.createdAt),
  'updatedAt': _iso(g.updatedAt),
  'members': [
    for (final m in g.members)
      {
        'id': m.id,
        'name': m.name,
        'self': m.isSelf,
        'active': m.isActive,
        'friendId': m.friendId,
        'createdAt': _iso(m.createdAt),
      },
  ],
  'expenses': [
    for (final e in g.expenses)
      {
        'id': e.id,
        'title': e.title,
        'amountMinor': e.amount,
        'payerId': e.payerId,
        'method': e.method.name,
        'category': e.category,
        'spentAt': _iso(e.spentAt),
        'note': e.note,
        'createdAt': _iso(e.createdAt),
        'updatedAt': _iso(e.updatedAt),
        'shares': e.shares,
        'inputs': e.inputs,
      },
  ],
  'repayments': [
    for (final p in g.repayments)
      {
        'id': p.id,
        'fromId': p.fromId,
        'toId': p.toId,
        'amountMinor': p.amount,
        'paidAt': _iso(p.paidAt),
        'note': p.note,
        'createdAt': _iso(p.createdAt),
      },
  ],
};

AppData _readData(_Row data, int version) {
  if (data['currency'] != 'TWD') _invalid();
  final friendIds = <String>{};
  final friends = _list(data['friends'], (raw) {
    final row = _fields(raw, 'id name archived');
    final id = _unique(row['id'], friendIds);
    if (id.startsWith('@')) _invalid(); // 保留給聚餐本人及臨時出席者。
    return SavedFriend(
      id: id,
      name: _string(row['name']),
      isArchived: _flag(row['archived']),
    );
  });
  // SQLite 的主鍵跨群組唯一，群組內的關聯另外檢查。
  final groupIds = <String>{};
  final memberIds = <String>{};
  final expenseIds = <String>{};
  final repaymentIds = <String>{};
  final groups = _list(data['groups'], (raw) {
    final row = _fields(
      raw,
      'id name category archived createdAt updatedAt members expenses repayments',
    );
    final memberNames = <String>{};
    final linkedFriends = <String>{};
    final members = _list(row['members'], (raw) {
      final m = _fields(raw, 'id name self active friendId createdAt');
      final name = _unique(m['name'], memberNames);
      if (name != name.trim()) _invalid();
      final friendId = m['friendId'] == null ? null : _string(m['friendId']);
      final isSelf = _flag(m['self']);
      final isActive = _flag(m['active']);
      if (isSelf && (!isActive || friendId != null)) _invalid();
      if (friendId != null &&
          (!friendIds.contains(friendId) || !linkedFriends.add(friendId))) {
        _invalid();
      }
      return Member(
        id: _unique(m['id'], memberIds),
        name: name,
        isSelf: isSelf,
        isActive: isActive,
        friendId: friendId,
        createdAt: _date(m['createdAt']),
      );
    });
    if (members.where((m) => m.isSelf).length != 1) _invalid();
    final localIds = members.map((m) => m.id).toSet();
    return Ledger(
      id: _unique(row['id'], groupIds),
      name: _string(row['name']),
      category: _string(row['category']),
      archived: _flag(row['archived']),
      createdAt: _date(row['createdAt']),
      updatedAt: _date(row['updatedAt']),
      members: members,
      expenses: _list(
        row['expenses'],
        (e) => _readExpense(e, localIds, expenseIds, version),
      ),
      repayments: _list(
        row['repayments'],
        (p) => _readRepayment(p, localIds, repaymentIds),
      ),
    );
  });

  final mealIds = <String>{};
  final meals = _list(data['quickMeals'], (raw) {
    const base = 'id createdAt totalMinor people shares';
    final row = _fields(raw, switch (version) {
      1 => '$base payerId',
      2 => '$base payerId recordedAsPersonalExpense',
      3 => '$base payments changeReceived recordedAsPersonalExpense',
      _ =>
        '$base payments changeReceived recordedAsPersonalExpense mealDate title',
    });
    final total = _amount(row['totalMinor']);
    final meal = QuickMeal.recorded(
      id: _unique(row['id'], mealIds),
      createdAt: _date(row['createdAt']),
      mealDate: QuickMeal.parseMealDate(row['mealDate']),
      title: version >= 4 ? _string(row['title'], allowEmpty: true) : null,
      total: total,
      payments: version < 3
          ? {_string(row['payerId']): total}
          : _map(row['payments'], _amount),
      changeReceived: version < 3
          ? const {}
          : _map(row['changeReceived'], _integer),
      people: _map(row['people'], _string),
      shares: _map(row['shares'], _integer),
      recordedAsPersonalExpense:
          version != 1 && _flag(row['recordedAsPersonalExpense']),
    );
    if (!meal.people.keys
        .where(meal.needsSavedFriend)
        .every(friendIds.contains)) {
      _invalid();
    }
    return meal;
  });
  return AppData(
    defaultName: '我',
    groups: groups,
    friends: friends,
    quickMeals: meals,
    mealExtras: version >= 5
        ? MealExtrasCodec.decodeBackup(data['mealExtras'], friendIds, meals)
        : const MealExtras.empty(),
  );
}

Expense _readExpense(
  Object? raw,
  Set<String> members,
  Set<String> expenseIds,
  int version,
) {
  final e = _fields(
    raw,
    'id title amountMinor payerId method category spentAt note createdAt updatedAt shares inputs',
  );
  final payerId = _string(e['payerId']);
  final amount = _amount(e['amountMinor']);
  final method = SplitMethod.values
      .where((m) => m.name == e['method'])
      .firstOrNull;
  final shares = _map(e['shares'], _integer);
  final inputs = _map(e['inputs'], _integer);
  if (method == null ||
      !members.contains(payerId) ||
      !shares.keys.every(members.contains)) {
    _invalid();
  }
  if (version < 4 && method == SplitMethod.equal && inputs.isNotEmpty) {
    _invalid();
  }
  final expected = SplitService.divideExpense(
    amount,
    method,
    shares.keys.toList(),
    inputs,
  );
  if (shares.entries.any((s) => expected[s.key] != s.value)) _invalid();
  return Expense(
    id: _unique(e['id'], expenseIds),
    title: _string(e['title']),
    amount: amount,
    payerId: payerId,
    method: method,
    category: _string(e['category']),
    spentAt: _date(e['spentAt']),
    note: _string(e['note'], allowEmpty: true),
    createdAt: _date(e['createdAt']),
    updatedAt: _date(e['updatedAt']),
    shares: shares,
    inputs: inputs,
  );
}

Repayment _readRepayment(
  Object? raw,
  Set<String> members,
  Set<String> repaymentIds,
) {
  final p = _fields(raw, 'id fromId toId amountMinor paidAt note createdAt');
  final from = _string(p['fromId']);
  final to = _string(p['toId']);
  if (from == to || !members.contains(from) || !members.contains(to)) {
    _invalid();
  }
  return Repayment(
    id: _unique(p['id'], repaymentIds),
    fromId: from,
    toId: to,
    amount: _amount(p['amountMinor']),
    paidAt: _date(p['paidAt']),
    note: _string(p['note'], allowEmpty: true),
    createdAt: _date(p['createdAt']),
  );
}
