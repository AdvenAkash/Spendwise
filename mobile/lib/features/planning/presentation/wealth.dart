import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../core/widgets/surfaces.dart';
import '../../ledger/presentation/common.dart';
import '../domain/debt.dart';
import '../domain/wealth.dart';
import 'providers.dart';
import 'finance.dart';

class Worth extends ConsumerWidget {
  const Worth(this.b, {super.key});
  final Book b;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final day = today(b), date = DateFormat.yMMMd(b.locale);
    final text = Theme.of(context).textTheme;
    final cards = b.accounts.where((a) => a.type == AccountType.creditCard);
    final holdings = itemsProvider((b, 'holding')),
        debts = itemsProvider((b, 'debt')),
        cycles = itemsProvider((b, 'cycle'));
    final h = ref.watch(holdings), d = ref.watch(debts), c = ref.watch(cycles);
    void invest([Item? row]) {
      final old = row == null ? null : Holding.read(row.data);
      var name = old?.name ?? '',
          cost = old == null ? '' : decimal(BigInt.from(old.cost), b.currency),
          value = old == null
              ? ''
              : decimal(BigInt.from(old.value), b.currency);
      editor(
        context,
        'Investment',
        (_, _) => [
          field('Asset or fund', name, (v) => name = v),
          field('Cost', cost, (v) => cost = v, amount: true),
          field('Current value', value, (v) => value = v, amount: true),
          const Text(
            'Enter a manual valuation. Include only assets outside your account balances.',
          ),
        ],
        () async => writeItem(
          ref,
          b,
          'holding',
          row,
          Holding(
            name.trim(),
            minor(cost, b.currency),
            minor(value, b.currency),
            day,
          ).toJson(),
        ),
      );
    }

    Widget investment(Item row) {
      final item = Holding.read(row.data);
      return ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(item.name),
        subtitle: Text(
          '${b.format(BigInt.from(item.value))} · ${date.format(item.asOf)}\nGain / loss ${b.format(BigInt.from(item.value - item.cost))}',
        ),
        onTap: () => invest(row),
        trailing: IconButton(
          tooltip: 'Remove investment',
          onPressed: () => confirmAction(
            context,
            'Remove ${item.name}?',
            'Remove',
            () => writeItem(ref, b, 'holding', row, null),
          ),
          icon: const Icon(Icons.delete_outline),
        ),
      );
    }

    Widget card(Account a, List<Item> rows) {
      final row = rows.where((r) => r.data['account'] == a.id).firstOrNull;
      final cycle = row == null ? null : CardCycle.read(row.data);
      final balance = b.balances[a.id] ?? BigInt.zero;
      void edit() {
        var close = cycle?.closing.toString() ?? '',
            grace = cycle?.grace.toString() ?? '',
            remind = cycle?.remind ?? false;
        final alerts = ref.read(alertsProvider);
        editor(
          context,
          'Billing cycle',
          (ctx, refresh) => [
            Text(a.name),
            field(
              'Statement day (1–31)',
              close,
              (v) => close = v,
              amount: true,
            ),
            field(
              'Days to pay after statement (1–28)',
              grace,
              (v) => grace = v,
              amount: true,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: remind,
              title: const Text('Remind me at 9 am on the due date'),
              onChanged: (v) => refresh(() => remind = v),
            ),
            const Text(
              'Estimated dates only. Check your issuer’s statement for the amount due. Record payments as transfers to the card.',
            ),
          ],
          () async {
            final next = CardCycle(
              a.id,
              int.tryParse(close, radix: 10) ?? 0,
              int.tryParse(grace, radix: 10) ?? 0,
              remind,
            );
            if (remind) {
              await alerts.allow();
            }
            if (!context.mounted) return;
            await writeItem(ref, b, 'cycle', row, next.toJson());
            if (context.mounted) {
              ref.invalidate(itemsProvider);
            }
            if (remind || cycle?.remind == true) {
              await alerts.card(b, next);
            }
          },
        );
      }

      return ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(a.name),
        subtitle: Text(
          '${balance.isNegative ? "Outstanding" : "Credit"} · ${b.format(balance.abs())}\n${cycle == null ? "Set billing cycle" : "Next close ${date.format(cycle.nextClose(day))}\nNext due ${date.format(cycle.nextDue(day))}${cycle.remind ? " · Reminder on" : ""}"}',
        ),
        trailing: IconButton(
          tooltip: 'Billing cycle',
          onPressed: edit,
          icon: const Icon(Icons.calendar_month_outlined),
        ),
      );
    }

    return result(
      h,
      (assets) => result(
        d,
        (loans) => result(c, (rules) {
          final worth = Wealth(
            b.balances.values,
            loans.map((r) => Debt.read(r.data)),
            assets.map((r) => Holding.read(r.data)),
          );
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Estimated net worth', style: text.titleMedium),
                    Text(b.format(worth.net), style: text.headlineMedium),
                    const Divider(height: 24),
                    Text('Assets · ${b.format(worth.assets)}'),
                    Text('Liabilities · ${b.format(worth.liabilities)}'),
                    const SizedBox(height: 8),
                    Text(
                      'Includes recorded balances, investments and outstanding loan principal in ${b.currency.code}. Count each asset or debt once.',
                      style: text.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Text('Investments', style: text.titleMedium),
              for (final row in assets) investment(row),
              if (assets.isNotEmpty)
                const Text('Tap an investment to update its value.'),
              OutlinedButton.icon(
                onPressed: () => invest(),
                icon: const Icon(Icons.add),
                label: const Text('Add investment'),
              ),
              const SizedBox(height: 20),
              Text('Credit cards', style: text.titleMedium),
              if (cards.isEmpty)
                const Text(
                  'Add a credit card in Accounts to set its billing cycle.',
                ),
              for (final a in cards) card(a, rules),
            ],
          );
        }, () => ref.invalidate(cycles)),
        () => ref.invalidate(debts),
      ),
      () => ref.invalidate(holdings),
    );
  }
}
