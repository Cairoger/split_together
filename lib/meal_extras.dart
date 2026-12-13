part of 'domain.dart';

class AvatarChoice {
  const AvatarChoice(this.portrait, this.color);
  final int portrait, color;

  bool get valid => portrait >= 0 && portrait < 24 && color >= 0 && color < 6;
}

class MealPreset {
  MealPreset({
    required this.id,
    required this.name,
    required List<String> memberIds,
  }) : memberIds = List.unmodifiable(memberIds);
  final String id, name;
  final List<String> memberIds;
}

// 舊餐編輯後，已標記的款項可能不再是建議。保留原來的雙方姓名供核對，
// 不能把同一人不同金額、同名的另一人或重用編號的新臨時參與者當成已付。
typedef MealTransferMark = ({
  String fromId,
  String toId,
  int amount,
  String fromName,
  String toName,
});

MealTransferMark mealMark(QuickMeal meal, Transfer t) => (
  fromId: t.fromId,
  toId: t.toId,
  amount: t.amount,
  fromName: meal.people[t.fromId]!,
  toName: meal.people[t.toId]!,
);

class MealProgress {
  MealProgress(this.meal, Iterable<MealTransferMark> marks)
    : _marks = Set.unmodifiable(marks);

  final QuickMeal meal;
  final Set<MealTransferMark> _marks;
  late final Set<MealTransferMark> _current = {
    for (final t in meal.transfers) mealMark(meal, t),
  };
  late final Set<MealTransferMark> review = Set.unmodifiable(
    _marks.difference(_current),
  );
  bool marked(Transfer t) => _marks.contains(mealMark(meal, t));
  int get confirmedCount => _marks.length - review.length;
  bool get unfinished =>
      review.isNotEmpty || confirmedCount < meal.transfers.length;

  ({int done, int total}) amounts({required bool incoming}) {
    var done = 0, total = 0;
    for (final transfer in meal.transfers) {
      if ((incoming ? transfer.toId : transfer.fromId) != quickMealSelfId) {
        continue;
      }
      total += transfer.amount;
      if (marked(transfer)) done += transfer.amount;
    }
    return (done: done, total: total);
  }
}

class MealExtras {
  const MealExtras.empty()
    : avatars = const {},
      presets = const [],
      marks = const {};
  MealExtras({
    required Map<String, AvatarChoice> avatars,
    required List<MealPreset> presets,
    required Map<String, List<MealTransferMark>> marks,
  }) : avatars = Map.unmodifiable(avatars),
       presets = List.unmodifiable(presets),
       marks = Map.unmodifiable(
         marks.map(
           (id, rows) =>
               MapEntry(id, List<MealTransferMark>.unmodifiable(rows)),
         ),
       );
  final Map<String, AvatarChoice> avatars;
  final List<MealPreset> presets;
  final Map<String, List<MealTransferMark>> marks;
  bool get isEmpty => avatars.isEmpty && presets.isEmpty && marks.isEmpty;

  // 空帳本也可能已有本人頭像。舊備份沒有頭像時保留此裝置的選擇。
  MealExtras restoredOver(MealExtras local) => MealExtras(
    avatars: {...local.avatars, ...avatars},
    presets: presets,
    marks: marks,
  );

  MealExtras withMarks(String mealId, List<MealTransferMark> rows) {
    final updated = {...marks}..remove(mealId);
    if (rows.isNotEmpty) updated[mealId] = rows;
    return MealExtras(avatars: avatars, presets: presets, marks: updated);
  }
}
