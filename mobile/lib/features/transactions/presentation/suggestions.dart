import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../../ledger/presentation/common.dart';
import 'entry.dart';

class SuggestionsTile extends StatelessWidget {
  const SuggestionsTile({super.key});
  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: const Icon(Icons.notifications_active_outlined),
    title: const Text('Payment suggestions'),
    subtitle: const Text('Optional · Review INR notifications'),
    onTap: () => Navigator.of(
      context,
      rootNavigator: true,
    ).push(MaterialPageRoute<void>(builder: (_) => const Suggestions())),
  );
}

class Suggestions extends ConsumerStatefulWidget {
  const Suggestions({super.key});
  @override
  ConsumerState<Suggestions> createState() => _SuggestionsState();
}

class _SuggestionsState extends ConsumerState<Suggestions>
    with WidgetsBindingObserver {
  static const channel = MethodChannel('spendwise/payments');
  late Future<Map> state;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    state = load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      refresh();
    }
  }

  Future<Map> load() async => (await channel.invokeMapMethod('read'))!;
  void refresh() => setState(() {
    state = load();
  });
  Future<void> send(String method, [Object? arg]) => attempt(context, () async {
    await channel.invokeMethod<void>(method, arg);
    if (mounted) refresh();
  });
  Future<void> review(Book b, Map row, Money money) async {
    final ledger = ref.read(ledgerProvider);
    final when = DateTime.fromMillisecondsSinceEpoch(row['time']);
    final kind = row['income'] ? EntryKind.income : EntryKind.expense;
    final possible = await ledger
        .history(
          HistoryQuery(
            kind: kind,
            min: money.minor,
            max: money.minor,
            start: when.subtract(const Duration(minutes: 10)),
            end: when.add(const Duration(minutes: 10)),
            limit: 1,
          ),
        )
        .first;
    if (!mounted) return;
    if (possible.isNotEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Possible duplicate'),
          content: const Text(
            'A similar amount was recorded within ten minutes. Review another entry?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Review anyway'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    var saved = false;
    await editEntry(
      context,
      ledger,
      b,
      suggestion: LedgerEntry(
        id: '',
        accountId: '',
        amount: money,
        kind: kind,
        occurredAt: when,
      ),
      onSaved: () => saved = true,
    );
    if (saved && mounted) {
      await send('dismiss', row['id']);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = bookProvider(null);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Payment suggestions'),
        actions: [
          IconButton(
            onPressed: refresh,
            tooltip: 'Refresh suggestions',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: result(
          ref.watch(p),
          (b) => FutureBuilder<Map>(
            future: state,
            builder: (ctx, snapshot) {
              if (snapshot.hasError) {
                return Center(
                  child: TextButton(
                    onPressed: refresh,
                    child: const Text('Could not read access. Retry'),
                  ),
                );
              }
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              final data = snapshot.requireData;
              final sources = Map<String, String>.from(data['sources']);
              final selected = Set<String>.from(data['selected']);
              final rows = List<Map>.from(data['items']);
              final access = data['access'] == true;
              Widget suggestion(Map row) {
                final money = Money.parse(row['value'], Currency.inr);
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '${row["income"] ? "Received" : "Paid"} · ${b.format(BigInt.from(money.minor))}',
                  ),
                  subtitle: Text(
                    '${sources[row["source"]]} · ${DateFormat.MMMd(b.locale).add_jm().format(b.local(DateTime.fromMillisecondsSinceEpoch(row["time"])))}',
                  ),
                  onTap: () => attempt(context, () => review(b, row, money)),
                  trailing: IconButton(
                    tooltip: 'Dismiss suggestion',
                    onPressed: () => send('dismiss', row['id']),
                    icon: const Icon(Icons.close),
                  ),
                );
              }

              return ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(
                    'Review before saving',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const Text(
                    'Android notification access can expose all notifications, including private messages. Spendwise checks only selected apps for English INR payments. Matching amounts, direction, app and time stay in memory up to 24 hours and may disappear on restart. Nothing is recorded until you save.',
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: () => send('access'),
                    child: Text(
                      access
                          ? 'Manage Android access'
                          : 'Open notification access',
                    ),
                  ),
                  if (access && selected.isNotEmpty) ...[
                    Text(
                      'Suggestions',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (b.hidden)
                      const Text('Show amounts on Home to review suggestions.')
                    else if (b.currency != Currency.inr)
                      const Text('Select an INR ledger to review.')
                    else if (rows.isEmpty)
                      const Text('No recent matches. Refresh after a payment.')
                    else ...[
                      const Text(
                        'Tap to review the account, category and amount.',
                      ),
                      for (final row in rows.reversed) suggestion(row),
                    ],
                  ],
                  const Divider(height: 32),
                  Text(
                    'Payment apps',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const Text(
                    'Choose apps and grant Android access to start. Turn off all sources to clear pending suggestions.',
                  ),
                  for (final source in sources.entries)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(source.value),
                      value: selected.contains(source.key),
                      onChanged: (value) {
                        final next = {...selected};
                        if (value) {
                          next.add(source.key);
                        } else {
                          next.remove(source.key);
                        }
                        send('select', next.toList());
                      },
                    ),
                ],
              );
            },
          ),
          () => ref.invalidate(p),
        ),
      ),
    );
  }
}
