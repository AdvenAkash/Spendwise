import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../core/widgets/surfaces.dart';
import '../../ledger/presentation/common.dart';
import '../domain/debt.dart';
import '../domain/plans.dart';
import 'finance.dart';

class Debts extends ConsumerWidget {
  const Debts(this.b, {super.key});
  final Book b;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = itemsProvider((b, 'debt'));
    final day = today(b), fmt = DateFormat.yMMMd(b.locale);
    String money(int n) => b.format(BigInt.from(n));
    String input(int n) => decimal(BigInt.from(n), b.currency);
    Future<void> save(Item? item, Debt? d) =>
        writeItem(ref, b, 'debt', item, d?.toJson());
    void edit([Item? item, Debt? d]) {
      var name = d?.name ?? '',
          principal = d == null ? '' : input(d.principal),
          emi = d == null ? '' : input(d.emi);
      var type = d?.type ?? DebtType.loan;
      var first = d?.first;
      editor(
        context,
        d == null ? 'New loan or IOU' : 'Edit details',
        (ctx, refresh) => [
          pick('Type', type, {
            for (final t in DebtType.values) t: t.label,
          }, (v) => refresh(() => type = v)),
          field('Person or lender', name, (v) => name = v),
          field(
            'Original principal (${b.currency.code})',
            principal,
            (v) => principal = v,
            amount: true,
          ),
          if (type == DebtType.loan)
            field('Monthly EMI', emi, (v) => emi = v, amount: true),
          OutlinedButton(
            onPressed: () async {
              final value = await showDatePicker(
                context: ctx,
                initialDate: first ?? day,
                firstDate: DateTime(1900),
                lastDate: DateTime(2200, 12, 31),
              );
              if (value != null && ctx.mounted) {
                refresh(() => first = calendar(isoDay(value)));
              }
            },
            child: Text(
              '${type == DebtType.loan ? "First EMI" : "Due date"} · ${first == null ? "Choose date" : fmt.format(first!)}',
            ),
          ),
          if (first != null && type != DebtType.loan)
            TextButton(
              onPressed: () => refresh(() => first = null),
              child: const Text('Clear date'),
            ),
          const Text(
            'Manual tracker. Record cash movements separately in Transactions.',
          ),
        ],
        () async => save(
          item,
          Debt(
            name.trim(),
            type,
            minor(principal, b.currency),
            type == DebtType.loan ? minor(emi, b.currency) : 0,
            first,
            d?.payments ?? [],
          ),
        ),
      );
    }

    Widget card(Item item) {
      final d = Debt.read(item.data);
      void pay() {
        var total = d.emi == 0 ? '' : input(d.emi), interest = '';
        editor(
          context,
          'Record repayment',
          (_, _) => [
            Text('Outstanding · ${money(d.balance)}'),
            field('Total paid', total, (v) => total = v, amount: true),
            field(
              'Interest included',
              interest,
              (v) => interest = v,
              amount: true,
            ),
            Text(
              'Recorded for ${fmt.format(day)}. Only principal reduces the balance.${d.type == DebtType.loan ? " Each payment advances one EMI." : ""}',
            ),
          ],
          () async => save(
            item,
            d.withPayments([
              ...d.payments,
              (
                total: minor(total, b.currency),
                interest: interest.trim().isEmpty
                    ? 0
                    : minor(interest, b.currency),
                day: day,
              ),
            ]),
          ),
        );
      }

      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${d.type.label} · ${d.name}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(
                d.balance == 0
                    ? 'Settled'
                    : '${d.type == DebtType.lent ? "To collect" : "To repay"} · ${money(d.balance)}',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              Text(
                'Principal ${money(d.principal)} · Interest ${b.format(d.interest)}',
              ),
              if (d.emi > 0) Text('Monthly EMI · ${money(d.emi)}'),
              if (d.due != null)
                Text(
                  '${d.due!.isBefore(day) ? "Overdue" : "Due"} · ${fmt.format(d.due!)}',
                ),
              if (d.payments.isNotEmpty)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text('Payments (${d.payments.length})'),
                  children: [
                    for (final p in d.payments.reversed)
                      Text(
                        '${fmt.format(p.day)} · ${money(p.total)} including ${money(p.interest)} interest',
                      ),
                    TextButton(
                      onPressed: () => confirmAction(
                        context,
                        'Undo the last payment?',
                        'Undo',
                        () => save(
                          item,
                          d.withPayments(
                            d.payments.sublist(0, d.payments.length - 1),
                          ),
                        ),
                      ),
                      child: const Text('Undo last payment'),
                    ),
                  ],
                ),
              Wrap(
                children: [
                  if (d.balance > 0)
                    FilledButton.tonal(
                      onPressed: pay,
                      child: const Text('Record payment'),
                    ),
                  IconButton(
                    tooltip: 'Edit loan',
                    onPressed: () => edit(item, d),
                    icon: const Icon(Icons.edit_outlined),
                  ),
                  IconButton(
                    tooltip: 'Delete loan',
                    onPressed: () => confirmAction(
                      context,
                      'Delete ${d.name} and its payment history?',
                      'Delete',
                      () => save(item, null),
                    ),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    return result(
      ref.watch(provider),
      (rows) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          FilledButton.icon(
            onPressed: () => edit(),
            icon: const Icon(Icons.add),
            label: const Text('Add loan or IOU'),
          ),
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 16),
              child: EmptyPanel(
                Icons.handshake_outlined,
                'No loans or IOUs',
                'Track monthly instalments and money lent or borrowed.',
              ),
            ),
          for (final item in rows) card(item),
        ],
      ),
      () => ref.invalidate(provider),
    );
  }
}
