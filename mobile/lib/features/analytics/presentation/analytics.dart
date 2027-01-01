import 'package:flutter/material.dart' hide Interval;
import 'package:intl/intl.dart';
import 'package:timezone/timezone.dart' as tz;
import '../../../core/widgets/surfaces.dart';
import '../../ledger/presentation/common.dart';
import '../domain/report.dart';
import 'providers.dart';
import '../../planning/presentation/review.dart';
import 'categories.dart';
import 'trends.dart';

class Analytics extends ConsumerStatefulWidget {
  const Analytics({super.key});
  @override
  ConsumerState<Analytics> createState() => _AnalyticsState();
}

class _AnalyticsState extends ConsumerState<Analytics>
    with WidgetsBindingObserver {
  Period period = Period.month;
  Interval interval = Interval.daily;
  DateTimeRange? custom;
  String? account;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) setState(() {});
  }

  Future<void> choose(Period value) async {
    if (value == Period.custom) {
      final range = await showDateRangePicker(
        context: context,
        firstDate: DateTime(1900),
        lastDate: DateTime(2200, 12, 31),
        initialDateRange: custom,
        helpText: 'Select reporting dates',
      );
      if (!mounted || range == null) return;
      custom = range;
    }
    setState(() {
      period = value;
      interval = switch (value) {
        Period.three || Period.six || Period.year => Interval.monthly,
        Period.custom when custom!.duration.inDays > 90 => Interval.monthly,
        _ => Interval.daily,
      };
    });
  }

  @override
  Widget build(
    BuildContext context,
  ) => result(ref.watch(analyticsBookProvider), (b) {
    final selected = b.accounts.any((a) => a.id == account) ? account : null;
    final selection = (
      period: period,
      today: civil(tz.TZDateTime.now(b.zone)),
      first: custom?.start,
      last: custom?.end,
      interval: interval,
      account: selected,
    );
    final theme = Theme.of(context);
    final date = DateFormat.yMMMd(b.locale);
    final window = Window.resolve(
      period,
      selection.today,
      first: custom?.start,
      last: custom?.end,
    );
    final report = b.hidden
        ? null
        : ref.watch(reportProvider((book: b, selection: selection)));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.tonalIcon(
          onPressed: () => Navigator.of(
            context,
            rootNavigator: true,
          ).push(MaterialPageRoute<void>(builder: (_) => const PlanReview())),
          icon: const Icon(Icons.savings_outlined),
          label: const Text('Plan & review'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () async {
            final choice = await showModalBottomSheet<Period>(
              context: context,
              showDragHandle: true,
              useSafeArea: true,
              builder: (ctx) => SafeArea(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final p in Period.values)
                      ListTile(
                        title: Text(p.label),
                        trailing: p == period ? const Icon(Icons.check) : null,
                        onTap: () => Navigator.pop(ctx, p),
                      ),
                  ],
                ),
              ),
            );
            if (mounted && choice != null) await choose(choice);
          },
          icon: const Icon(Icons.calendar_month_outlined),
          label: Text(period.label),
        ),
        const SizedBox(height: 6),
        Text(
          '${date.format(window.start)} – ${date.format(window.last)} · ${b.currency.code}',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 18),
        if (report == null) ...[
          const EmptyPanel(
            Icons.visibility_off_outlined,
            'Amounts hidden',
            'Charts and summaries are hidden on this device.',
          ),
          TextButton(
            onPressed: () =>
                attempt(context, () => ref.read(ledgerProvider).hide(false)),
            child: const Text('Show amounts'),
          ),
        ] else if (b.postings.isEmpty && b.accounts.isEmpty)
          const EmptyPanel(
            Icons.insights_rounded,
            'No trends yet',
            'Add an account and record transactions to see your financial summary.',
          )
        else ...[
          _Summary(b, report),
          const SizedBox(height: 16),
          if (report.expenses == BigInt.zero && report.income == BigInt.zero)
            const Padding(
              padding: EdgeInsets.only(bottom: 16),
              child: Text('No income or expenses in this period.'),
            ),
          if (report.categories.isNotEmpty) ...[
            CategoryPanel(b, report),
            const SizedBox(height: 16),
          ],
          Text('Trends', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final option in Interval.values)
                ChoiceChip(
                  label: Text(switch (option) {
                    Interval.daily => 'Daily',
                    Interval.weekly => 'Weekly',
                    Interval.monthly => 'Monthly',
                  }),
                  selected: interval == option,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => interval = option),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Trends(
            b,
            report,
            selected,
            (id) => setState(() => account = id),
            key: ValueKey((
              period,
              custom,
              interval,
              b.currency,
              b.zone.name,
              selection.today,
            )),
          ),
          const SizedBox(height: 24),
        ],
      ],
    );
  }, () => ref.invalidate(analyticsBookProvider));
}

class _Summary extends StatelessWidget {
  const _Summary(this.book, this.report);
  final Book book;
  final Report report;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final top = report.current.isEmpty ? null : report.categories.first;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Net cash flow', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(book.format(report.net), style: theme.textTheme.headlineLarge),
          const SizedBox(height: 8),
          Text('Savings rate  ·  ${report.rate}'),
          const Divider(height: 28),
          for (final item in [
            ('Income', book.format(report.income)),
            ('Expenses', book.format(report.expenses)),
            ('Daily average', book.format(report.daily)),
            (
              'Largest expense',
              report.largest == BigInt.zero ? '—' : book.format(report.largest),
            ),
            (
              'Top category',
              top == null ? '—' : book.category(top)?.name ?? 'Uncategorized',
            ),
          ])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 12,
                children: [
                  Text(item.$1),
                  Text(item.$2, style: theme.textTheme.titleSmall),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
