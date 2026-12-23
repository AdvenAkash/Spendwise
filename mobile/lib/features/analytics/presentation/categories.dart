import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../core/widgets/surfaces.dart';
import '../../ledger/presentation/common.dart';
import '../../transactions/presentation/entry.dart';
import '../domain/report.dart';
import 'providers.dart';

class CategoryPanel extends StatelessWidget {
  const CategoryPanel(this.book, this.report, {super.key});
  final Book book;
  final Report report;
  String name(String id) => book.category(id)?.name ?? 'Uncategorized';

  void open(BuildContext context, String id) {
    var limit = 40;
    var query = report.window.details(book, id, limit + 1);
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(name(id))),
          body: SafeArea(
            child: StatefulBuilder(
              builder: (context, refresh) => Consumer(
                builder: (context, ref, _) {
                  final provider = historyProvider(query);
                  final current =
                      ref.watch(analyticsBookProvider).value ?? book;
                  return result(ref.watch(provider), (rows) {
                    if (rows.isEmpty) {
                      return const Center(
                        child: Text('No expenses for these dates.'),
                      );
                    }
                    return ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: rows.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        if (index == limit) {
                          return TextButton(
                            onPressed: () => refresh(() {
                              limit += 40;
                              query = report.window.details(
                                book,
                                id,
                                limit + 1,
                              );
                            }),
                            child: const Text('Load more'),
                          );
                        }
                        return EntryTile(
                          current,
                          rows[index],
                          key: ValueKey(rows[index].id),
                        );
                      },
                    );
                  }, () => ref.invalidate(provider));
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final window = report.window;
    final date = DateFormat.yMMMd(book.locale);
    final ids = report.categories.where(report.current.containsKey).toList();
    Color color(String id) => Color(book.category(id)?.color ?? 0xff64748b);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Spending by category', style: theme.textTheme.titleMedium),
          if (ids.isNotEmpty) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 190,
              child: LayoutBuilder(
                builder: (context, box) {
                  final radius = box.maxWidth < 190 ? box.maxWidth / 2 : 95.0;
                  return Stack(
                    alignment: Alignment.center,
                    children: [
                      Positioned.fill(
                        child: PieChart(
                          PieChartData(
                            startDegreeOffset: -90,
                            centerSpaceRadius: radius * 0.68,
                            sectionsSpace: ids.length > 1 ? 2 : 0,
                            pieTouchData: PieTouchData(
                              touchCallback: (event, response) {
                                final index =
                                    response
                                        ?.touchedSection
                                        ?.touchedSectionIndex ??
                                    -1;
                                if (event is FlTapUpEvent &&
                                    index >= 0 &&
                                    index < ids.length) {
                                  open(context, ids[index]);
                                }
                              },
                            ),
                            sections: [
                              for (final id in ids)
                                PieChartSectionData(
                                  color: color(id),
                                  radius: radius * 0.27,
                                  showTitle: false,
                                  value:
                                      ((report.amount(id) *
                                                  BigInt.from(1000000)) ~/
                                              report.expenses)
                                          .toDouble()
                                          .clamp(1.0, 1000000.0),
                                ),
                            ],
                          ),
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 220),
                        ),
                      ),
                      IgnorePointer(
                        child: SizedBox(
                          width: radius * 1.24,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text('Spent'),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  book.format(report.expenses),
                                  style: theme.textTheme.titleMedium,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
          ],
          Text(
            'Compared with ${date.format(window.priorStart)} – ${date.format(shift(window.priorEnd, -1))}',
          ),
          const SizedBox(height: 8),
          for (final id in report.categories)
            Builder(
              builder: (context) {
                final diff = report.difference(id);
                final change = diff == BigInt.zero
                    ? 'Unchanged'
                    : '${book.format(diff.abs())} ${diff.isNegative ? 'less' : 'more'}';
                final active = report.current.containsKey(id);
                return InkWell(
                  onTap: active ? () => open(context, id) : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Row(
                      children: [
                        CircleAvatar(radius: 6, backgroundColor: color(id)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(name(id), style: theme.textTheme.titleSmall),
                              Text(
                                '${book.format(report.amount(id))} · ${report.share(id)}',
                              ),
                              Text(change, style: theme.textTheme.bodySmall),
                            ],
                          ),
                        ),
                        if (active) const Icon(Icons.chevron_right),
                      ],
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}
