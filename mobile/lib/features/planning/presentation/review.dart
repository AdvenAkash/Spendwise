import 'dart:async';
import 'package:flutter/material.dart' hide Interval;
import 'package:intl/intl.dart';
import '../../../core/widgets/surfaces.dart';
import '../../analytics/domain/report.dart';
import '../../analytics/presentation/providers.dart';
import '../../ledger/presentation/common.dart';
import '../domain/review.dart';
import 'planning.dart';
import 'providers.dart';
import 'goals.dart';
import 'debts.dart';
import 'wealth.dart';

class PlanReview extends ConsumerStatefulWidget {
  const PlanReview({super.key});
  @override
  ConsumerState<PlanReview> createState() => _PlanReviewState();
}

class _PlanReviewState extends ConsumerState<PlanReview> {
  Timer? midnight;
  @override
  void dispose() {
    midnight?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 5,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Plan & review'),
        bottom: const TabBar(
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [
            Tab(text: 'Review'),
            Tab(text: 'Goals'),
            Tab(text: 'Bills'),
            Tab(text: 'Loans'),
            Tab(text: 'Worth'),
          ],
        ),
      ),
      body: SafeArea(
        child: result(
          ref.watch(analyticsBookProvider),
          (b) {
            final day = today(b);
            midnight?.cancel();
            midnight = Timer(
              b
                  .date(day.year, day.month, day.day + 1)
                  .difference(DateTime.now()),
              () {
                if (mounted) ref.invalidate(analyticsBookProvider);
              },
            );
            if (b.hidden) {
              return const Center(
                child: EmptyPanel(
                  Icons.visibility_off_outlined,
                  'Amounts hidden',
                  'Show amounts on Home to review your plans.',
                ),
              );
            }
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: TabBarView(
                  children: [
                    _Review(b, day),
                    Goals(b),
                    _Bills(b, day),
                    Debts(b),
                    Worth(b),
                  ],
                ),
              ),
            );
          },
          () => ref.invalidate(analyticsBookProvider),
        ),
      ),
    ),
  );
}

class _Review extends ConsumerStatefulWidget {
  const _Review(this.book, this.day);
  final Book book;
  final DateTime day;
  @override
  ConsumerState<_Review> createState() => _ReviewState();
}

class _ReviewState extends ConsumerState<_Review> {
  Period period = Period.month;
  @override
  Widget build(BuildContext context) {
    final b = widget.book, day = widget.day;
    final text = Theme.of(context).textTheme;
    final report = ref.watch(
      reportProvider((
        book: b,
        selection: (
          period: period,
          today: day,
          first: null,
          last: null,
          interval: Interval.daily,
          account: null,
        ),
      )),
    );
    final window = report.window;
    final budgets = budgetsProvider(b);
    final date = DateFormat.MMMd(b.locale);
    String category(String id) => b.category(id)?.name ?? 'Other';
    final rise = report.biggestRise;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final p in [Period.week, Period.month, Period.last])
              ChoiceChip(
                showCheckmark: false,
                label: Text(p.label),
                selected: period == p,
                onSelected: (_) => setState(() => period = p),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${date.format(window.start)} – ${date.format(window.last)} · Net cash flow',
                style: text.labelLarge,
              ),
              Text(b.format(report.net), style: text.headlineSmall),
              const SizedBox(height: 12),
              _Line('Income', b.format(report.income)),
              _Line('Expenses', b.format(report.expenses)),
              if (report.income > BigInt.zero)
                _Line('Savings rate', report.rate),
              if (report.income == BigInt.zero &&
                  report.expenses == BigInt.zero)
                const Text('No income or expenses recorded.'),
            ],
          ),
        ),
        if (period == Period.month) ...[
          const SizedBox(height: 12),
          result(ref.watch(budgets), (rows) {
            final overall = rows.where((r) => r.category == null).firstOrNull;
            final pace = overall == null
                ? null
                : SpendingPace(day, overall, report.expenses);
            return Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Daily allowance', style: text.titleMedium),
                  if (pace == null)
                    const Text(
                      'Set an overall monthly budget to calculate your daily allowance.',
                    )
                  else ...[
                    Text(
                      b.format(pace.allowance),
                      style: text.headlineSmall?.copyWith(
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                    Text(
                      pace.remaining.isNegative
                          ? '${b.format(-pace.remaining)} over budget'
                          : '${b.format(pace.remaining)} left for ${pace.days} ${pace.days == 1 ? 'day' : 'days'} including today',
                    ),
                    const Divider(height: 24),
                    _Line('Projected month total', b.format(pace.forecast)),
                    Text(
                      'Based on average daily expenses so far. ${pace.forecast > BigInt.from(overall!.limit) ? "Above budget at this pace." : "Within budget at this pace."}',
                      style: text.bodySmall,
                    ),
                  ],
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => planning(context),
                      child: Text(
                        overall == null ? 'Set budget' : 'Manage budgets',
                      ),
                    ),
                  ),
                ],
              ),
            );
          }, () => ref.invalidate(budgets)),
        ],
        if (report.expenses > BigInt.zero) ...[
          const SizedBox(height: 12),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Spending insights', style: text.titleMedium),
                const SizedBox(height: 8),
                Text(
                  '${category(report.categories.first)} accounted for ${report.share(report.categories.first)} of spending (${b.format(report.amount(report.categories.first))}).',
                ),
                if (rise != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Biggest increase vs ${date.format(window.priorStart)} – ${date.format(shift(window.priorEnd, -1))} · ${category(rise)} rose by ${b.format(report.difference(rise))}.',
                  ),
                ],
                const SizedBox(height: 12),
                _Line('Daily average', b.format(report.daily)),
                _Line('Largest expense', b.format(report.largest)),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Daily spending', style: text.titleMedium),
              Text(
                '${report.completedNoSpendDays(day)} completed days without recorded expenses',
              ),
              const SizedBox(height: 12),
              _Heatmap(b, report),
              const SizedBox(height: 8),
              Text(
                'Stronger colour means more spent. Hold a date for its total.',
                style: text.bodySmall,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Heatmap extends StatelessWidget {
  const _Heatmap(this.book, this.report);
  final Book book;
  final Report report;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final max = report.buckets
        .map((d) => d.expenses)
        .reduce((a, b) => a > b ? a : b);
    final offset = report.window.start.weekday - 1;
    final date = DateFormat.MMMd(book.locale);
    Widget tile(Bucket d) {
      final level = max == BigInt.zero
          ? 0
          : (d.expenses * BigInt.from(4) ~/ max).toInt();
      final color = d.expenses == BigInt.zero
          ? colors.surfaceContainerHighest
          : Color.alphaBlend(
              colors.primary.withAlpha(60 + level * 48),
              colors.surface,
            );
      return Tooltip(
        message: '${date.format(d.start)} · ${book.format(d.expenses)}',
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '${d.start.day}',
                style: TextStyle(
                  color:
                      ThemeData.estimateBrightnessForColor(color) ==
                          Brightness.dark
                      ? Colors.white
                      : Colors.black,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return GridView.count(
      crossAxisCount: 7,
      crossAxisSpacing: 4,
      mainAxisSpacing: 4,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      children: [
        for (final s in 'MTWTFSS'.split('')) Center(child: Text(s)),
        for (var i = 0; i < offset; i++) const SizedBox.shrink(),
        for (final d in report.buckets) tile(d),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.name, this.value);
  final String name, value;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 8,
      children: [
        Text(name),
        Text(value, style: Theme.of(context).textTheme.titleSmall),
      ],
    ),
  );
}

class _Bills extends ConsumerWidget {
  const _Bills(this.b, this.day);
  final Book b;
  final DateTime day;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = rulesProvider(b);
    final text = Theme.of(context).textTheme;
    final date = DateFormat.yMMMd(b.locale);
    return result(ref.watch(provider), (rows) {
      final bills = rows.where((r) => r.bill).toList();
      final month = advance(day, day.day, Frequency.monthly);
      final year = advance(day, day.day, Frequency.yearly);
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Subscriptions', style: text.titleMedium),
                if (bills.any((r) => r.subscription)) ...[
                  _Line(
                    'Through ${date.format(shift(month, -1))}',
                    b.format(subscriptionCost(bills, day, month)),
                  ),
                  _Line(
                    'Through ${date.format(shift(year, -1))}',
                    b.format(subscriptionCost(bills, day, year)),
                  ),
                  Text(
                    'One month and 12 months from today. Overdue charges are excluded.',
                    style: text.bodySmall,
                  ),
                ] else
                  const Text(
                    'Turn on “Track as subscription” in a recurring expense to see upcoming costs.',
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => planning(context, recurring: true),
            icon: const Icon(Icons.event_repeat),
            label: const Text('Manage recurring entries'),
          ),
          const SizedBox(height: 20),
          Text('Bills by due date', style: text.titleMedium),
          const SizedBox(height: 8),
          if (bills.isEmpty)
            const EmptyPanel(
              Icons.event_available,
              'No upcoming bills',
              'Active recurring expenses appear here until completed.',
            ),
          for (final r in bills)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Line(
                      r.label.isEmpty
                          ? b.category(r.category)?.name ?? 'Expense'
                          : r.label,
                      b.format(BigInt.from(r.amount)),
                    ),
                    Text(
                      '${r.due.isBefore(day)
                          ? "Overdue"
                          : r.due == day
                          ? "Today"
                          : "Upcoming"} · ${date.format(r.due)}',
                      style: text.bodyMedium?.copyWith(
                        color: r.due.isBefore(day)
                            ? Theme.of(context).colorScheme.error
                            : null,
                      ),
                    ),
                    Text(
                      '${r.frequency.name}${r.subscription ? " subscription" : ""} · ${b.accountName(r.account)}',
                      style: text.bodySmall,
                    ),
                    if (r.reminder)
                      Text(
                        'Reminder · ${date.format(r.reminderDate(b))} at 9 am',
                        style: text.bodySmall,
                      ),
                    if (!r.due.isAfter(day))
                      OutlinedButton(
                        onPressed: () => attempt(
                          context,
                          () => ref.read(plansProvider).confirm(b, r),
                        ),
                        child: const Text('Confirm & record'),
                      ),
                  ],
                ),
              ),
            ),
        ],
      );
    }, () => ref.invalidate(provider));
  }
}
