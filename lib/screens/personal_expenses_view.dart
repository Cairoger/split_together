import 'package:material_ui/material_ui.dart';

import '../domain.dart';
import '../state.dart';
import '../ui.dart';
import 'quick_meal_result_screen.dart';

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

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final current = DateTime(now.year, now.month);
    final month = _selected ?? current;
    final expenses = AppScope.of(context).data
        .personalExpenses(month, monthOnly: true);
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
        if (expenses.meals.isEmpty)
          const EmptyCard(
            Icons.receipt_long_outlined,
            '這個月還沒有支出紀錄',
            '在聚餐結果點『記入我的支出』，就會出現在這裡',
          ),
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
                  const Text('快速聚餐'),
                ],
              ),
              subtitle: Text('${shortDate(meal.createdAt)} · 餐飲'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () =>
                  openPage<void>(context, QuickMealResultScreen(meal: meal)),
            ),
          ),
      ],
    );
  }
}
