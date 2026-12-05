import 'domain.dart';

typedef MealTransferStep = ({
  Transfer transfer,
  int dueBefore,
  int dueAfter,
  int receivableBefore,
  int receivableAfter,
});

typedef MealPersonCalculation = ({
  List<int> sent,
  List<int> received,
  int burden,
  int remaining,
});

/// 依照原建議的順序模擬轉帳。所有金額以分計，剩餘餘額沿用正應收、負應付。
class MealCalculation {
  final List<MealTransferStep> steps;
  final Map<String, MealPersonCalculation> people;

  MealCalculation._(this.steps, this.people);

  factory MealCalculation(QuickMeal meal) {
    final remaining = Map.of(meal.balances);
    final sent = {for (final id in meal.people.keys) id: <int>[]};
    final received = {for (final id in meal.people.keys) id: <int>[]};
    final steps = <MealTransferStep>[];

    for (final transfer in meal.transfers) {
      final from = transfer.fromId;
      final to = transfer.toId;
      final due = -remaining[from]!;
      final receivable = remaining[to]!;
      remaining[from] = transfer.amount - due;
      remaining[to] = receivable - transfer.amount;
      sent[from]!.add(transfer.amount);
      received[to]!.add(transfer.amount);
      steps.add((
        transfer: transfer,
        dueBefore: due,
        dueAfter: -remaining[from]!,
        receivableBefore: receivable,
        receivableAfter: remaining[to]!,
      ));
    }

    // 直接驗算實墊加轉出、減轉入，讓結果可以和保存的分攤獨立核對。
    final people = <String, MealPersonCalculation>{};
    for (final id in meal.people.keys) {
      final outgoing = sent[id]!;
      final incoming = received[id]!;
      final burden =
          meal.netPaidBy(id) +
          outgoing.fold<int>(0, (sum, n) => sum + n) -
          incoming.fold<int>(0, (sum, n) => sum + n);
      people[id] = (
        sent: List<int>.unmodifiable(outgoing),
        received: List<int>.unmodifiable(incoming),
        burden: burden,
        remaining: remaining[id]!,
      );
    }
    return MealCalculation._(
      List.unmodifiable(steps),
      Map.unmodifiable(people),
    );
  }
}
