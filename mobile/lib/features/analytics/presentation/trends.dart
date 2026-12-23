import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart' hide Interval;
import 'package:intl/intl.dart';
import '../../../core/widgets/surfaces.dart';
import '../../ledger/presentation/common.dart';
import '../domain/report.dart';

enum _Metric {
  spending('Spending'),
  balance('Balance'),
  savings('Savings');

  const _Metric(this.label);
  final String label;
  BigInt value(Bucket b) => switch (this) {
    spending => b.expenses,
    balance => b.closing,
    savings => b.savings,
  };
}

// Only bounded, unitless drawing coordinates cross the chart API.
double _position(BigInt value, BigInt scale) =>
    ((value * BigInt.from(10000)) ~/ scale).toDouble();
BigInt _scale(Iterable<BigInt> values) =>
    values.fold(BigInt.one, (max, n) => n.abs() > max ? n.abs() : max);

class Trends extends StatefulWidget {
  const Trends(this.book, this.report, this.account, this.select, {super.key});
  final Book book;
  final Report report;
  final String? account;
  final ValueChanged<String?> select;
  @override
  State<Trends> createState() => _TrendsState();
}

class _TrendsState extends State<Trends> {
  _Metric metric = _Metric.spending;
  late int selected = widget.report.buckets.length - 1;
  void select(int index) {
    if (index >= 0 &&
        index < widget.report.buckets.length &&
        selected != index) {
      setState(() => selected = index);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final green = Color(dark ? 0xff22c55e : 0xff047857);
    final red = Color(dark ? 0xfff87171 : 0xffbe123c);
    final accent = dark
        ? theme.colorScheme.inversePrimary
        : theme.colorScheme.primary;
    final book = widget.book;
    final all = widget.report.buckets;
    final count = MediaQuery.sizeOf(context).width < 380 ? 7 : 10;
    final end = all.length - ((all.length - 1 - selected) ~/ count) * count;
    final start = end > count ? end - count : 0;
    final rows = all.sublist(start, end);
    final current = all[selected];
    final date = DateFormat.yMMMd(book.locale);
    final short = DateFormat.MMMd(book.locale);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);
    final grid = FlGridData(
      drawVerticalLine: false,
      horizontalInterval: 2500,
      getDrawingHorizontalLine: (y) => FlLine(
        color: theme.colorScheme.outlineVariant,
        strokeWidth: y == 0 ? 2 : 1,
      ),
    );
    final scale = _scale(rows.expand((b) => [b.income, b.expenses]));
    final values = rows.map(metric.value).toList();
    final lineScale = _scale(values);
    final negative = values.any((v) => v.isNegative);
    final positive = values.any((v) => v > BigInt.zero);
    final border = FlBorderData(show: false);
    const titles = FlTitlesData(show: false);
    Widget controls() => Row(
      children: [
        IconButton(
          tooltip: 'Earlier interval',
          onPressed: selected > 0 ? () => select(selected - 1) : null,
          icon: const Icon(Icons.chevron_left),
        ),
        Expanded(
          child: Text(
            current.start == current.last
                ? date.format(current.start)
                : '${date.format(current.start)} – ${date.format(current.last)}',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleSmall,
          ),
        ),
        IconButton(
          tooltip: 'Later interval',
          onPressed: selected < all.length - 1
              ? () => select(selected + 1)
              : null,
          icon: const Icon(Icons.chevron_right),
        ),
      ],
    );
    Widget axis() => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        children: [
          Text(short.format(rows.first.start)),
          if (rows.length > 1) Text(short.format(rows.last.last)),
        ],
      ),
    );
    BarChartRodData bar(BigInt value, Color color, int i) => BarChartRodData(
      toY: _position(value, scale),
      width: 7,
      borderRadius: BorderRadius.circular(3),
      color: i + start == selected ? color : color.withValues(alpha: 0.55),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Income vs expenses', style: theme.textTheme.titleMedium),
              controls(),
              Wrap(
                spacing: 16,
                runSpacing: 8,
                children: [
                  for (final (label, n, color) in [
                    ('Income', current.income, green),
                    ('Expenses', current.expenses, red),
                  ])
                    Text(
                      '$label  ${book.format(n)}',
                      style: theme.textTheme.titleSmall?.copyWith(color: color),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              SizedBox(
                height: 144,
                child: BarChart(
                  BarChartData(
                    minY: 0,
                    maxY: 10500,
                    borderData: border,
                    titlesData: titles,
                    gridData: grid,
                    barTouchData: BarTouchData(
                      handleBuiltInTouches: false,
                      touchCallback: (event, response) {
                        final index = response?.spot?.touchedBarGroupIndex;
                        if (event is FlTapUpEvent &&
                            index != null &&
                            index >= 0) {
                          select(start + index);
                        }
                      },
                    ),
                    barGroups: [
                      for (final (i, b) in rows.indexed)
                        BarChartGroupData(
                          x: i,
                          barsSpace: 2,
                          barRods: [
                            bar(b.income, green, i),
                            bar(b.expenses, red, i),
                          ],
                        ),
                    ],
                  ),
                  duration: duration,
                ),
              ),
              axis(),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Over time', style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final m in _Metric.values)
                    ChoiceChip(
                      label: Text(m.label),
                      showCheckmark: false,
                      selected: m == metric,
                      onSelected: (_) => setState(() => metric = m),
                    ),
                ],
              ),
              if (metric == _Metric.balance) ...[
                const SizedBox(height: 12),
                pick(
                  'Balance for',
                  widget.account ?? '',
                  {
                    '': 'All accounts',
                    for (final a in book.accounts) a.id: a.name,
                  },
                  (v) => widget.select(v.isEmpty ? null : v),
                ),
              ],
              controls(),
              Text(
                metric == _Metric.balance ? 'Closing balance' : metric.label,
              ),
              Text(
                book.format(metric.value(current)),
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 144,
                child: LineChart(
                  LineChartData(
                    minX: -0.25,
                    maxX: rows.length - 0.75,
                    minY: negative ? -10500 : -500,
                    maxY: positive || !negative ? 10500 : 500,
                    gridData: grid,
                    titlesData: titles,
                    borderData: border,
                    lineTouchData: LineTouchData(
                      handleBuiltInTouches: false,
                      touchCallback: (event, response) {
                        final point = response?.lineBarSpots?.firstOrNull;
                        if (event is FlTapUpEvent && point != null) {
                          select(start + point.spotIndex);
                        }
                      },
                    ),
                    lineBarsData: [
                      LineChartBarData(
                        spots: [
                          for (final (i, n) in values.indexed)
                            FlSpot(i.toDouble(), _position(n, lineScale)),
                        ],
                        color: accent,
                        barWidth: 3,
                        isStrokeCapRound: true,
                        dotData: FlDotData(
                          getDotPainter: (spot, percent, bar, index) =>
                              FlDotCirclePainter(
                                radius: start + index == selected ? 5 : 2.5,
                                color: accent,
                                strokeWidth: 1,
                                strokeColor: theme.colorScheme.surface,
                              ),
                        ),
                      ),
                    ],
                  ),
                  duration: duration,
                ),
              ),
              axis(),
            ],
          ),
        ),
      ],
    );
  }
}
