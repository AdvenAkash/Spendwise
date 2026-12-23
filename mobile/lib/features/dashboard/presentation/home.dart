import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../planning/presentation/planning.dart';
import '../../ledger/presentation/common.dart';
import '../../ledger/presentation/manage.dart';
import '../../transactions/presentation/entry.dart';

class Home extends ConsumerStatefulWidget {
  const Home({super.key});
  @override
  ConsumerState<Home> createState() => _HomeState();
}

class _HomeState extends ConsumerState<Home> {
  DateTime? month;
  HistoryQuery? recent;
  @override
  Widget build(BuildContext context) {
    final provider = bookProvider(month);
    return result(ref.watch(provider), (b) {
      if (recent?.start != b.start || recent?.end != b.end) {
        recent = HistoryQuery(start: b.start, end: b.end, limit: 5);
      }
      final history = historyProvider(recent!);
      final ledger = ref.read(ledgerProvider);
      final theme = Theme.of(context);
      final top = b.spending.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      final dark = theme.brightness == Brightness.dark;
      final date = b.month;
      Widget heading(String title, String label, VoidCallback action) => Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(title, style: theme.textTheme.titleMedium),
          TextButton(onPressed: action, child: Text(label)),
        ],
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Color(dark ? 0xff37318d : 0xff4f46e5),
              borderRadius: BorderRadius.circular(24),
            ),
            child: DefaultTextStyle(
              style: const TextStyle(color: Colors.white, fontSize: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(child: Text('Total balance')),
                      IconButton(
                        tooltip: b.hidden ? 'Show amounts' : 'Hide amounts',
                        color: Colors.white,
                        icon: Icon(
                          b.hidden
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                        ),
                        onPressed: () =>
                            attempt(context, () => ledger.hide(!b.hidden)),
                      ),
                    ],
                  ),
                  if (b.accounts.isEmpty) ...[
                    const Text('No accounts yet'),
                    const SizedBox(height: 12),
                    FilledButton.tonal(
                      onPressed: () => editAccount(context, ledger, b),
                      child: const Text('Add account'),
                    ),
                  ] else ...[
                    AnimatedSize(
                      duration: const Duration(milliseconds: 180),
                      child: Text(
                        b.format(b.total),
                        style: const TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.bold,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () => manage(context),
                      icon: const Icon(Icons.account_balance_wallet_outlined),
                      label: Text('Accounts · ${b.currency.code}'),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (b.accounts.isNotEmpty) ...[
            Row(
              children: [
                IconButton(
                  tooltip: 'Previous month',
                  onPressed: () => setState(
                    () => month = DateTime(date.year, date.month - 1),
                  ),
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Text(
                    DateFormat.yMMMM(b.locale).format(date),
                    style: theme.textTheme.titleMedium,
                    textAlign: TextAlign.center,
                  ),
                ),
                IconButton(
                  tooltip: 'Next month',
                  onPressed: () => setState(
                    () => month = DateTime(date.year, date.month + 1),
                  ),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final item in [
              (
                'Income',
                b.income,
                Icons.south_west,
                Color(dark ? 0xff22c55e : 0xff047857),
              ),
              (
                'Expenses',
                b.expense,
                Icons.north_east,
                Color(dark ? 0xfff87171 : 0xffbe123c),
              ),
              (
                'Savings · ${b.hidden ? '••' : b.rate}',
                b.savings,
                Icons.savings_outlined,
                theme.colorScheme.onSurface,
              ),
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Material(
                  color: theme.colorScheme.surface,
                  borderRadius: BorderRadius.circular(16),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      runSpacing: 6,
                      children: [
                        Wrap(
                          spacing: 8,
                          children: [
                            Icon(item.$3, color: item.$4, size: 20),
                            Text(item.$1),
                          ],
                        ),
                        Text(
                          b.format(item.$2),
                          style: theme.textTheme.titleMedium,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (!b.hidden && b.previousExpense > BigInt.zero)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(b.spendingComparison),
              ),
          ],
          heading(
            'Recent activity',
            'View all',
            () => context.go('/transactions'),
          ),
          result(
            ref.watch(history),
            (rows) => rows.isEmpty
                ? const Text('No transactions yet')
                : Column(
                    children: [
                      for (final e in rows)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: EntryTile(b, e, key: ValueKey(e.id)),
                        ),
                    ],
                  ),
            () => ref.invalidate(history),
          ),
          const SizedBox(height: 16),
          BudgetPreview(b),
          heading(
            'Top spending',
            'Categories',
            () => manage(context, categories: true),
          ),
          if (top.isEmpty) const Text('No spending recorded this month.'),
          for (final item in top.take(3))
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: badge(b.category(item.key)),
              title: Text(b.category(item.key)?.name ?? 'Uncategorized'),
              subtitle: Text(b.format(item.value)),
            ),
          const SizedBox(height: 90),
        ],
      );
    }, () => ref.invalidate(provider));
  }
}
