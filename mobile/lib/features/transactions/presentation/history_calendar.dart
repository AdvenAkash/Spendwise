import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../ledger/domain/book.dart';

Future<DateTime?> historyCalendar(
  BuildContext context,
  Ledger ledger,
  Book book,
  DateTime? selected,
) {
  final today = book.local(DateTime.now());
  final start = selected ?? today;
  var month = DateTime(start.year, start.month);
  var days = ledger.activeDays(book, month);
  return showModalBottomSheet<DateTime>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => StatefulBuilder(
      builder: (ctx, refresh) {
        final labels = MaterialLocalizations.of(ctx);
        final first = labels.firstDayOfWeekIndex;
        final offset = (month.weekday - first) % 7;
        final count = DateUtils.getDaysInMonth(month.year, month.month);
        final colors = Theme.of(ctx).colorScheme;
        void move(int delta) => refresh(() {
          month = DateTime(month.year, month.month + delta);
          days = ledger.activeDays(book, month);
        });
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 18),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Previous month',
                      onPressed: month.year == 1900 && month.month == 1
                          ? null
                          : () => move(-1),
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Expanded(
                      child: Text(
                        DateFormat.yMMMM(book.locale).format(month),
                        textAlign: TextAlign.center,
                        style: Theme.of(ctx).textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Next month',
                      onPressed: month.year == 2200 && month.month == 12
                          ? null
                          : () => move(1),
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    for (var i = 0; i < 7; i++)
                      Expanded(
                        child: Center(
                          child: Text(labels.narrowWeekdays[(first + i) % 7]),
                        ),
                      ),
                  ],
                ),
                StreamBuilder<Set<int>>(
                  key: ValueKey(days),
                  stream: days,
                  builder: (context, state) {
                    if (state.hasError) {
                      return TextButton(
                        onPressed: () => move(0),
                        child: const Text('Could not load activity. Retry'),
                      );
                    }
                    final active = state.data ?? const <int>{};
                    Widget cell(int d) {
                      if (d < 1 || d > count) return const SizedBox.shrink();
                      final date = DateTime(month.year, month.month, d);
                      final picked = DateUtils.isSameDay(selected, date);
                      final ink = picked ? colors.onPrimary : colors.primary;
                      return Semantics(
                        label:
                            '${DateFormat.yMMMMd(book.locale).format(date)}${active.contains(d) ? ', has transactions' : ''}',
                        selected: picked,
                        child: TextButton(
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            shape: CircleBorder(
                              side: DateUtils.isSameDay(today, date)
                                  ? BorderSide(color: colors.primary)
                                  : BorderSide.none,
                            ),
                            backgroundColor: picked ? colors.primary : null,
                            foregroundColor: picked ? ink : colors.onSurface,
                          ),
                          onPressed: () => Navigator.pop(ctx, date),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('$d'),
                              const SizedBox(height: 2),
                              SizedBox.square(
                                dimension: 5,
                                child: active.contains(d)
                                    ? DecoratedBox(
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: ink,
                                        ),
                                      )
                                    : null,
                              ),
                            ],
                          ),
                        ),
                      );
                    }

                    return Column(
                      children: [
                        if (!state.hasData) const LinearProgressIndicator(),
                        for (var week = 0; week * 7 < offset + count; week++)
                          Row(
                            children: [
                              for (var i = 0; i < 7; i++)
                                Expanded(
                                  child: cell(week * 7 + i - offset + 1),
                                ),
                            ],
                          ),
                        const SizedBox(height: 8),
                        Text(
                          active.isEmpty && state.hasData
                              ? 'No transactions this month.'
                              : 'Dots mark days with transactions.',
                        ),
                        const Text('Choose a day to filter history.'),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
