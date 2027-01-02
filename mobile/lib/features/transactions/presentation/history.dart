import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../ledger/presentation/common.dart';
import 'entry.dart';
import 'history_calendar.dart';

class History extends ConsumerStatefulWidget {
  const History({super.key});
  @override
  ConsumerState<History> createState() => _HistoryState();
}

class _HistoryState extends ConsumerState<History> {
  Timer? _searchDelay;

  @override
  void dispose() {
    _searchDelay?.cancel();
    super.dispose();
  }

  void _search(String value) {
    _searchDelay?.cancel();
    void apply() {
      if (value == search) return;
      setState(() {
        search = value;
        limit = 40;
        update(last!);
      });
    }

    if (value.isEmpty) {
      apply();
    } else {
      _searchDelay = Timer(const Duration(milliseconds: 200), apply);
    }
  }

  String search = '',
      account = '',
      category = '',
      kind = '',
      tag = '',
      low = '',
      high = '';
  Ordering order = Ordering.newest;
  DateTimeRange? range;
  int limit = 40;
  late HistoryQuery query;
  HistoryQuery? _previousPage;
  Book? last;
  void update(Book b, {bool loadMore = false}) {
    _previousPage = loadMore ? query : null;
    final dates = range;
    query = HistoryQuery(
      search: search,
      kind: kind.isEmpty ? null : EntryKind.values.byName(kind),
      account: account.isEmpty ? null : account,
      category: category.isEmpty ? null : category,
      tag: tag,
      min: low.isEmpty ? null : minor(low, b.currency),
      max: high.isEmpty ? null : minor(high, b.currency),
      order: order,
      limit: limit + 1,
      start: dates == null
          ? null
          : b.date(dates.start.year, dates.start.month, dates.start.day),
      end: dates == null
          ? null
          : b.date(dates.end.year, dates.end.month, dates.end.day + 1),
    );
  }

  void filters(Book b) {
    var a = account,
        c = category,
        k = kind,
        t = tag,
        l = low,
        h = high,
        o = order,
        r = range;
    editor(
      context,
      'Filter & sort',
      (ctx, refresh) => [
        pick('Order', o, {
          Ordering.newest: 'Newest first',
          Ordering.oldest: 'Oldest first',
          Ordering.largest: 'Largest first',
          Ordering.smallest: 'Smallest first',
        }, (v) => refresh(() => o = v)),
        pick('Type', k, {
          '': 'Any type',
          for (final e in kinds.entries) e.key.name: e.value,
        }, (v) => refresh(() => k = v)),
        pick('Account', a, {
          '': 'Any account',
          for (final x in b.accounts) x.id: x.name,
        }, (v) => refresh(() => a = v)),
        pick('Category', c, {
          '': 'Any category',
          for (final x in b.categories) x.id: '${x.name} · ${x.kind.name}',
        }, (v) => refresh(() => c = v)),
        OutlinedButton(
          onPressed: () async {
            final d = await showDateRangePicker(
              context: ctx,
              firstDate: DateTime(1900),
              lastDate: DateTime(2200, 12, 31),
              initialDateRange: r,
            );
            if (ctx.mounted && d != null) refresh(() => r = d);
          },
          child: Text(
            r == null
                ? 'Select date range'
                : '${DateFormat.yMMMd(b.locale).format(r!.start)} – ${DateFormat.yMMMd(b.locale).format(r!.end)}',
          ),
        ),
        if (r != null)
          TextButton(
            onPressed: () => refresh(() => r = null),
            child: const Text('Clear dates'),
          ),
        field('Minimum amount', l, (v) => l = v, amount: true),
        field('Maximum amount', h, (v) => h = v, amount: true),
        field('Tag', t, (v) => t = v, length: 32),
      ],
      () async {
        final min = l.trim().isEmpty ? 0 : minor(l, b.currency);
        if (min < 0 || h.trim().isNotEmpty && minor(h, b.currency) < min) {
          throw const FormatException('Check the amount range.');
        }
        setState(() {
          account = a;
          category = c;
          kind = k;
          tag = t.trim();
          low = l.trim();
          high = h.trim();
          order = o;
          range = r;
          limit = 40;
          update(b);
        });
      },
      action: 'Apply',
    );
  }

  @override
  Widget build(BuildContext context) => result(ref.watch(bookProvider(null)), (
    b,
  ) {
    final currencyChanged = last?.currency != b.currency;
    if (currencyChanged) {
      // Account IDs and decimal precision belong to the previous ledger.
      account = low = high = '';
      limit = 40;
    }
    if (currencyChanged || last?.zone.name != b.zone.name) {
      update(b);
    }
    last = b;
    final provider = historyProvider(query);
    final page = ref.watch(provider);
    // Keep the mounted list and its ScrollPosition until the larger result
    // arrives. Search and filter changes always start from a fresh list.
    final previous = _previousPage;
    final appending = previous != null && !page.hasValue;
    final visible = appending ? ref.watch(historyProvider(previous)) : page;
    final filtered =
        [account, category, kind, tag, low, high].any((v) => v.isNotEmpty) ||
        range != null ||
        order != Ordering.newest;
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                maxLength: 120,
                decoration: const InputDecoration(
                  counterText: '',
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search transactions',
                  border: OutlineInputBorder(),
                ),
                onChanged: _search,
              ),
            ),
            IconButton(
              tooltip: 'Calendar',
              icon: const Icon(Icons.calendar_month_outlined),
              onPressed: () async {
                FocusScope.of(context).unfocus();
                final day = await historyCalendar(
                  context,
                  ref.read(ledgerProvider),
                  b,
                  range?.start,
                );
                if (!mounted || day == null) return;
                setState(() {
                  range = DateTimeRange(start: day, end: day);
                  limit = 40;
                  update(b);
                });
              },
            ),
            IconButton(
              tooltip: 'Filter & sort',
              onPressed: () => filters(b),
              icon: const Icon(Icons.tune),
            ),
          ],
        ),
        if (filtered)
          TextButton(
            onPressed: () => setState(() {
              account = category = kind = tag = low = high = '';
              range = null;
              order = Ordering.newest;
              limit = 40;
              update(b);
            }),
            child: Text(
              range != null && DateUtils.isSameDay(range!.start, range!.end)
                  ? '${DateFormat.yMMMd(b.locale).format(range!.start)} · Clear filters'
                  : 'Clear filters',
            ),
          ),
        Expanded(
          child: result(visible, (rows) {
            if (rows.isEmpty) {
              return Center(
                child: Text(
                  search.isEmpty && !filtered
                      ? 'Income, expenses and transfers will appear here in date order.'
                      : 'No matching transactions.',
                ),
              );
            }
            return ListView.builder(
              key: ValueKey((
                search,
                account,
                category,
                kind,
                tag,
                low,
                high,
                order,
                range,
              )),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.only(bottom: 100),
              itemCount: rows.length,
              itemBuilder: (context, i) {
                if (appending && i == rows.length - 1) {
                  return SizedBox(
                    height: 48,
                    child: page.hasError
                        ? TextButton(
                            onPressed: () => ref.invalidate(provider),
                            child: const Text('Retry loading more'),
                          )
                        : const Center(
                            child: CircularProgressIndicator(
                              semanticsLabel: 'Loading more transactions',
                            ),
                          ),
                  );
                }
                if (i == limit) {
                  return TextButton(
                    onPressed: () => setState(() {
                      limit += 40;
                      update(b, loadMore: true);
                    }),
                    child: const Text('Load more'),
                  );
                }
                final day = b.local(rows[i].occurredAt);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (i == 0 ||
                        !DateUtils.isSameDay(
                          day,
                          b.local(rows[i - 1].occurredAt),
                        ))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        child: Text(
                          DateFormat.yMMMEd(b.locale).format(day),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                    EntryTile(
                      b,
                      rows[i],
                      key: ValueKey(rows[i].id),
                      swipeActions: true,
                    ),
                    const SizedBox(height: 8),
                  ],
                );
              },
            );
          }, () => ref.invalidate(provider)),
        ),
      ],
    );
  }, () => ref.invalidate(bookProvider(null)));
}
