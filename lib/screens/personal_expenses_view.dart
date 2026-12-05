import 'package:material_ui/material_ui.dart';

import '../domain.dart';
import '../state.dart';
import '../ui.dart';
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
    setState(() => _selected = month);
  }

  Widget _empty(List<QuickMeal> meals) {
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
    final pending = meals.any(
      (m) => m.selfShare > 0 && !m.recordedAsPersonalExpense,
    );
    final latest = meals
        .where((m) => m.recordedAsPersonalExpense)
        .firstOrNull
        ?.mealDate;
    return EmptyCard(
      Icons.receipt_long_outlined,
      '這個月還沒有支出紀錄',
      pending
          ? '有尚未記帳的聚餐。打開聚餐結果，點「記入我的支出」，餐費會列在用餐當月。'
          : latest != null
          ? '可用上方箭頭切換月份，或直接查看最近有餐費的月份。'
          : '目前沒有可記入的本人餐費。只有自己有分攤金額的聚餐才能記入。',
      action: Wrap(
        alignment: WrapAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [
          if (pending || latest == null)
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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return PageBody(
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
              child: Text(
                '${month.year} 年 ${month.month} 月',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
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
          color: colors.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(20),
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
        ),
        const SectionTitle('當月支出明細'),
        if (expenses.meals.isEmpty) _empty(data.quickMeals),
        for (final meal in expenses.meals)
          Card(
            child: ListTile(
              key: ValueKey('personal-expense-${meal.id}'),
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
    );
  }
}
