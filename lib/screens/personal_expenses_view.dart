import 'package:material_ui/material_ui.dart';

import '../domain.dart';
import '../state.dart';
import '../ui.dart';
import '../warm_ui.dart';
import 'quick_meal_result_screen.dart';
import 'quick_meal_screen.dart';

class PersonalExpensesView extends StatefulWidget {
  const PersonalExpensesView({super.key});

  @override
  State<PersonalExpensesView> createState() => _PersonalExpensesViewState();
}

class _PersonalExpensesViewState extends State<PersonalExpensesView> {
  static const _monthId = 'personal-expenses-month';
  DateTime? _selected;
  double _direction = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _selected ??= PageStorage.maybeOf(
      context,
    )?.readState(context, identifier: _monthId) as DateTime?;
  }

  void _select(DateTime? month) {
    PageStorage.maybeOf(context)
        ?.writeState(context, month, identifier: _monthId);
    final now = DateTime.now();
    final current = DateTime(now.year, now.month);
    _direction = (month ?? current).compareTo(_selected ?? current).toDouble();
    if (_direction != 0) WarmMotion.select();
    setState(() => _selected = month);
  }

  Future<void> _pickMonth(DateTime month, List<QuickMeal> meals) async {
    var year = month.year;
    final years = <int>{
      for (var y = 1900; y <= 2100; y++) y,
      year,
      for (final meal in meals) meal.mealDate.year,
    }.toList()..sort();
    final cellWidth = MediaQuery.textScalerOf(context).scale(14) > 18
        ? 116.0
        : 76.0;
    final picked = await showDialog<DateTime>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          scrollable: true,
          title: const Text('選擇年月'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButton<int>(
                value: year,
                isExpanded: true,
                menuMaxHeight: 320,
                itemHeight: null,
                items: [
                  for (final y in years)
                    DropdownMenuItem(value: y, child: Text('$y 年')),
                ],
                onChanged: (y) {
                  if (y != null) update(() => year = y);
                },
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var m = 1; m <= 12; m++)
                    Semantics(
                      selected: month.year == year && month.month == m,
                      child: SizedBox(
                        width: cellWidth,
                        child: OutlinedButton(
                          style: month.year == year && month.month == m
                              ? OutlinedButton.styleFrom(
                                  padding: EdgeInsets.zero,
                                  foregroundColor: Theme.of(context)
                                      .colorScheme
                                      .onPrimaryContainer,
                                  backgroundColor: Theme.of(context)
                                      .colorScheme
                                      .primaryContainer,
                                  side: BorderSide(
                                    width: 2,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .primary,
                                  ),
                                )
                              : OutlinedButton.styleFrom(
                                  padding: EdgeInsets.zero,
                                ),
                          onPressed: () =>
                              Navigator.pop(context, DateTime(year, m)),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (month.year == year && month.month == m)
                                const Icon(Icons.check, size: 16),
                              Flexible(child: Text('$m 月')),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
          ],
        ),
      ),
    );
    if (mounted && picked != null) _select(picked);
  }

  Widget _empty(List<QuickMeal> meals, bool hasPending) {
    if (meals.isEmpty) {
      return EmptyCard(
        Icons.restaurant_outlined,
        '還沒有聚餐紀錄',
        '儲存聚餐後，在結果頁點「記入我的支出」，就能記下自己的餐費。',
        action: FilledButton(
          onPressed: () => openPage<void>(context, const QuickMealScreen()),
          child: const Text('開始聚餐分帳'),
        ),
      );
    }
    final latestEligible = meals
        .where((m) => m.selfShare > 0)
        .firstOrNull
        ?.mealDate;
    final latest = meals
        .where((m) => m.recordedAsPersonalExpense)
        .firstOrNull
        ?.mealDate;
    return EmptyCard(
      Icons.receipt_long_outlined,
      '這個月還沒有支出紀錄',
      hasPending
          ? '打開聚餐結果，點「記入我的支出」，餐費會列在用餐當月。'
          : latestEligible != null
          ? '點上方年月或用箭頭切換月份，查看其他月份的餐費。'
          : '目前沒有可記入的本人餐費。只有自己有分攤金額的聚餐才能記入。',
      action: Wrap(
        alignment: WrapAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [
          if (hasPending || latest == null)
            OutlinedButton(
              onPressed: () =>
                  openPage<void>(context, const QuickMealHistoryScreen()),
              child: const Text('查看聚餐紀錄'),
            ),
          if (latest != null)
            OutlinedButton(
              onPressed: () => _select(DateTime(latest.year, latest.month)),
              child: Text('切換到 ${latest.year} 年 ${latest.month} 月'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final current = DateTime(now.year, now.month);
    final month = _selected ?? current;
    final data = AppScope.of(context).data;
    final expenses = data.personalExpenses(month, monthOnly: true);
    final pendingCount = _pendingMeals(data.quickMeals, month).length;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return WarmReveal(
      token: month,
      offset: Offset(_direction * 18, 0),
      child: PageBody(
        key: PageStorageKey(month),
        children: [
          Row(
            children: [
              IconButton(
                tooltip: '上個月',
                onPressed: () => _select(DateTime(month.year, month.month - 1)),
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Tooltip(
                  message: '選擇年月',
                  child: TextButton(
                    onPressed: () => _pickMonth(month, data.quickMeals),
                    child: Text(
                      '${month.year} 年 ${month.month} 月',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: '下個月',
                onPressed: () => _select(DateTime(month.year, month.month + 1)),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          if (month != current)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => _select(null),
                child: const Text('回到本月'),
              ),
            ),
          Card(
            color: Colors.transparent,
            shape: const RoundedRectangleBorder(
              borderRadius: LedgerStyle.radius,
            ),
            child: WarmPanel(
              padding: const EdgeInsets.all(20),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${month.month} 月我的餐費',
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: colors.onPrimaryContainer,
                          ),
                        ),
                        const SizedBox(height: 8),
                        LedgerAmount(
                          Money.format(expenses.monthTotal),
                          prominent: true,
                          color: colors.onPrimaryContainer,
                        ),
                      ],
                    ),
                  ),
                  if (MediaQuery.sizeOf(context).width >= 355 &&
                      MediaQuery.textScalerOf(context).scale(16) <= 19 &&
                      Money.format(expenses.monthTotal).length <= 11)
                    const TableArt(TablePicture.purse, width: 104, height: 88),
                ],
              ),
            ),
          ),
          if (pendingCount > 0)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () =>
                    openPage<void>(context, _PendingMealsScreen(month: month)),
                child: Text('這個月有 $pendingCount 餐尚未記入｜查看'),
              ),
            ),
          const SectionTitle('當月支出明細'),
          if (expenses.meals.isEmpty) _empty(data.quickMeals, pendingCount > 0),
          for (final meal in expenses.meals)
            Card(
              child: ListTile(
                key: ValueKey('personal-expense-${meal.id}'),
                leading: MediaQuery.textScalerOf(context).scale(16) > 19
                    ? null
                    : TableArt(mealPicture(meal.title), width: 44, height: 44),
                title: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    LedgerAmount(Money.format(meal.selfShare)),
                    Text(meal.displayTitle),
                  ],
                ),
                subtitle: Text('${shortDate(meal.mealDate)} · 餐飲'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () =>
                    openPage<void>(context, QuickMealResultScreen(meal: meal)),
              ),
            ),
        ],
      ),
    );
  }
}

Iterable<QuickMeal> _pendingMeals(List<QuickMeal> meals, DateTime month) =>
    meals.where(
      (meal) =>
          meal.selfShare > 0 &&
          !meal.recordedAsPersonalExpense &&
          meal.mealDate.year == month.year &&
          meal.mealDate.month == month.month,
    );

class _PendingMealsScreen extends StatelessWidget {
  const _PendingMealsScreen({required this.month});
  final DateTime month;

  @override
  Widget build(BuildContext context) {
    final meals = _pendingMeals(
      AppScope.of(context).data.quickMeals,
      month,
    ).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('尚未記入的餐費')),
      body: PageBody(
        children: [
          SectionTitle('${month.year} 年 ${month.month} 月'),
          if (meals.isEmpty)
            const Text('這個月沒有尚未記入的餐費。')
          else
            const Text('點選一餐查看結果，再決定是否「記入我的支出」。'),
          for (final meal in meals)
            QuickMealHistoryTile(key: ValueKey(meal.id), meal: meal),
        ],
      ),
    );
  }
}
