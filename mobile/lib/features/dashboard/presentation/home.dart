import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../planning/presentation/planning.dart';
import '../../ledger/presentation/common.dart';
import '../../ledger/presentation/manage.dart';
import '../../transactions/presentation/entry.dart';
import '../../settings/presentation/personalization.dart';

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
    final show = ref.watch(displayProvider).has;
    return result(ref.watch(provider), (b) {
      if (recent?.start != b.start || recent?.end != b.end) {
        recent = HistoryQuery(start: b.start, end: b.end, limit: 5);
      }
      final history = historyProvider(recent!);
      final ledger = ref.read(ledgerProvider);
      final theme = Theme.of(context);
      final top = b.spending.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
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
          _Summary(b, () => attempt(context, () => ledger.hide(!b.hidden))),
          _MonthBar(b, (value) => setState(() => month = value)),
          if (show(DisplayOption.metrics)) _Metrics(b),
          const SizedBox(height: 10),
          if (b.accounts.isEmpty) ...[
            const Text('No accounts yet'),
            FilledButton.tonal(
              onPressed: () => editAccount(context, ledger, b),
              child: const Text('Add account'),
            ),
          ],
          if (show(DisplayOption.accounts) && b.accounts.isNotEmpty) ...[
            heading('Current balances', 'Accounts', () => manage(context)),
            for (final account in b.accounts.where((a) => !a.archived))
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: accountBadge(account),
                title: Text(account.name),
                subtitle: Text(b.format(b.balances[account.id]!)),
                onTap: () => editAccount(context, ledger, b, account),
              ),
          ],
          if (show(DisplayOption.recent)) ...[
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
          ],
          if (show(DisplayOption.budgets)) BudgetPreview(b),
          if (show(DisplayOption.spending)) ...[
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
          ],
          const SizedBox(height: 90),
        ],
      );
    }, () => ref.invalidate(provider));
  }
}

class _Summary extends ConsumerWidget {
  const _Summary(this.book, this.toggle);
  final Book book;
  final VoidCallback toggle;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final display = ref.watch(displayProvider);
    final animate =
        display.has(DisplayOption.motion) &&
        !book.hidden &&
        !MediaQuery.disableAnimationsOf(context);
    Widget half(String name, BigInt amount, IconData icon, Color tint) =>
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: tint,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(icon, size: 18, color: Colors.white),
                      ),
                      const SizedBox(width: 8),
                      Text(name),
                    ],
                  ),
                ),
                const SizedBox(height: 5),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey(book.format(amount)),
                    tween: Tween(begin: animate ? 0.0 : 1.0, end: 1.0),
                    duration: animate
                        ? const Duration(milliseconds: 180)
                        : Duration.zero,
                    curve: Curves.easeOut,
                    builder: (_, progress, child) => Transform.translate(
                      offset: Offset(0, 5 * (1 - progress)),
                      child: child,
                    ),
                    child: Text(
                      book.format(amount),
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 22),
      decoration: BoxDecoration(
        color: Color(dark ? display.accent.banner : display.accent.light),
        borderRadius: BorderRadius.circular(22),
      ),
      child: DefaultTextStyle(
        style: const TextStyle(color: Colors.white, fontSize: 15),
        child: Column(
          children: [
            Row(
              children: [
                const SizedBox(width: 5),
                const Icon(
                  Icons.calendar_today_outlined,
                  color: Colors.white,
                  size: 17,
                ),
                const SizedBox(width: 9),
                const Expanded(child: Text('Monthly Summary')),
                IconButton(
                  tooltip: book.hidden ? 'Show amounts' : 'Hide amounts',
                  color: Colors.white,
                  icon: Icon(
                    book.hidden
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                  onPressed: toggle,
                ),
              ],
            ),
            const SizedBox(height: 7),
            IntrinsicHeight(
              child: Row(
                children: [
                  half(
                    'Income',
                    book.income,
                    Icons.arrow_downward,
                    const Color(0xff207e68),
                  ),
                  const VerticalDivider(color: Colors.white38, width: 12),
                  half(
                    'Expenses',
                    book.expense,
                    Icons.north_east,
                    const Color(0xffa04c69),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MonthBar extends StatelessWidget {
  const _MonthBar(this.book, this.select);
  final Book book;
  final ValueChanged<DateTime> select;

  Future<void> pick(BuildContext context) async {
    var year = book.month.year;
    final picked = await showDialog<DateTime>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          insetPadding: const EdgeInsets.all(16),
          title: Row(
            children: [
              IconButton(
                tooltip: 'Previous year',
                onPressed: year > 1900 ? () => update(() => year--) : null,
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(child: Center(child: Text('$year'))),
              IconButton(
                tooltip: 'Next year',
                onPressed: year < 2200 ? () => update(() => year++) : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Wrap(
              alignment: WrapAlignment.center,
              children: [
                for (var i = 1; i <= 12; i++)
                  SizedBox(
                    width: 76,
                    child: TextButton(
                      style: year == book.month.year && i == book.month.month
                          ? TextButton.styleFrom(
                              backgroundColor: Theme.of(
                                context,
                              ).colorScheme.primaryContainer,
                            )
                          : null,
                      onPressed: () =>
                          Navigator.pop(context, DateTime(year, i)),
                      child: Text(
                        DateFormat.MMM(book.locale).format(DateTime(year, i)),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );
    if (context.mounted && picked != null) select(picked);
  }

  @override
  Widget build(BuildContext context) {
    final date = book.month;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final style = OutlinedButton.styleFrom(
      backgroundColor: colors.surface,
      foregroundColor: colors.onSurface,
      side: BorderSide(color: colors.outlineVariant),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      minimumSize: const Size(44, 34),
    );
    Widget arrow(int offset) {
      final target = DateTime(date.year, date.month + offset);
      return Tooltip(
        message: offset < 0 ? 'Previous month' : 'Next month',
        excludeFromSemantics: true,
        child: OutlinedButton(
          style: style,
          onPressed: target.year >= 1900 && target.year <= 2200
              ? () => select(target)
              : null,
          child: Icon(
            offset < 0 ? Icons.chevron_left : Icons.chevron_right,
            semanticLabel: offset < 0 ? 'Previous month' : 'Next month',
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
      child: Row(
        children: [
          arrow(-1),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton(
              style: style,
              onPressed: () => pick(context),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.calendar_today_outlined, size: 16),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      DateFormat.yMMMM(book.locale).format(date),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(width: 6),
                  const Icon(Icons.expand_more, size: 18),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          arrow(1),
        ],
      ),
    );
  }
}

class _Metrics extends StatelessWidget {
  const _Metrics(this.book);
  final Book book;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    final good = Color(dark ? 0xff86efac : 0xff047857);
    final bad = Color(dark ? 0xfff87171 : 0xffbe123c);
    final delta = book.expense - book.previousExpense;
    final neutral = colors.onSurfaceVariant;
    Widget pill(String label, Color tone, [IconData? icon]) => Container(
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 9),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: dark ? 0.19 : 0.1),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) Icon(icon, size: 16, color: tone),
          Text(
            label,
            style: TextStyle(
              color: tone,
              fontWeight: FontWeight.bold,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
    Widget card(String label, IconData icon, Widget content) => Expanded(
      child: Container(
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(16),
        ),
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 17),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(fontSize: 12, color: neutral),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Center(
              child: FittedBox(fit: BoxFit.scaleDown, child: content),
            ),
          ],
        ),
      ),
    );
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          card(
            'Net Cash Flow',
            Icons.savings_outlined,
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  book.format(book.savings),
                  style: TextStyle(
                    fontSize: 19,
                    color: colors.onSurface,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (!book.hidden) ...[
                  const SizedBox(width: 8),
                  Tooltip(
                    message: 'Savings rate',
                    child: pill(
                      book.rate,
                      book.income == BigInt.zero
                          ? neutral
                          : book.savings.isNegative
                          ? bad
                          : good,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          card(
            'vs. Previous Month',
            Icons.bar_chart,
            Semantics(
              label: book.spendingComparison,
              excludeSemantics: true,
              child: pill(
                book.hidden || delta <= BigInt.zero
                    ? book.format(delta)
                    : '+${book.format(delta)}',
                book.hidden || delta == BigInt.zero
                    ? neutral
                    : delta.isNegative
                    ? good
                    : bad,
                book.hidden || delta == BigInt.zero
                    ? null
                    : delta.isNegative
                    ? Icons.arrow_downward
                    : Icons.arrow_upward,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
