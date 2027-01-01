import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../core/widgets/surfaces.dart';
import '../../ledger/presentation/common.dart';
import 'providers.dart';

class Goals extends ConsumerWidget {
  const Goals(this.b, {super.key});
  final Book b;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = goalsProvider(b);
    final store = ref.watch(plansProvider);
    final date = DateFormat.yMMMd(b.locale);
    final text = Theme.of(context).textTheme;
    final day = today(b);
    String amount(int n) => b.format(BigInt.from(n));
    void edit([SavingsGoal? g]) {
      var name = g?.name ?? '';
      var target = g == null ? '' : decimal(BigInt.from(g.target), b.currency);
      var saved = g == null ? '' : decimal(BigInt.from(g.saved), b.currency);
      var deadline = g?.deadline;
      editor(
        context,
        g == null ? 'New savings goal' : 'Update goal',
        (ctx, refresh) => [
          field('Goal name', name, (v) => name = v),
          field(
            'Target (${b.currency.code})',
            target,
            (v) => target = v,
            amount: true,
          ),
          field('Saved so far', saved, (v) => saved = v, amount: true),
          OutlinedButton.icon(
            icon: const Icon(Icons.event_outlined),
            label: Text(
              deadline == null
                  ? 'Add deadline'
                  : 'Due ${date.format(deadline!)}',
            ),
            onPressed: () async {
              final d = await showDatePicker(
                context: ctx,
                initialDate: deadline ?? day,
                firstDate: DateTime(1900),
                lastDate: DateTime(2200, 12, 31),
              );
              if (ctx.mounted && d != null) {
                refresh(() => deadline = calendar(isoDay(d)));
              }
            },
          ),
          if (deadline != null)
            TextButton(
              onPressed: () => refresh(() => deadline = null),
              child: const Text('Remove deadline'),
            ),
          const Text(
            'Update the saved total manually. Account balances stay unchanged.',
          ),
        ],
        () async {
          await store.saveGoal(
            b,
            SavingsGoal(
              g?.id ?? '',
              name,
              minor(target, b.currency),
              saved.trim().isEmpty ? 0 : minor(saved, b.currency),
              deadline,
            ),
          );
          if (context.mounted) ref.invalidate(provider);
        },
      );
    }

    Future<void> remove(SavingsGoal g) async {
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Delete savings goal?'),
          content: Text(
            'Remove “${g.name}” and its progress? Account balances stay unchanged.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete'),
            ),
          ],
        ),
      );
      if (yes == true && context.mounted) {
        await attempt(context, () async {
          await store.removeGoal(b, g.id);
          if (context.mounted) ref.invalidate(provider);
        });
      }
    }

    return result(
      ref.watch(provider),
      (rows) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          FilledButton.icon(
            onPressed: () => edit(),
            icon: const Icon(Icons.add),
            label: const Text('Add goal'),
          ),
          const SizedBox(height: 16),
          if (rows.isEmpty)
            const EmptyPanel(
              Icons.savings_outlined,
              'No savings goals yet',
              'Choose a target and update your progress as you save.',
            ),
          for (final g in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(g.name, style: text.titleLarge)),
                        IconButton(
                          tooltip: 'Delete goal',
                          onPressed: () => remove(g),
                          icon: const Icon(Icons.delete_outline),
                        ),
                      ],
                    ),
                    Text(
                      '${amount(g.saved)} of ${amount(g.target)} · ${g.percent}%',
                    ),
                    const SizedBox(height: 10),
                    LinearProgressIndicator(
                      value: g.percent / 100,
                      minHeight: 8,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      g.complete
                          ? 'Goal reached'
                          : '${amount(g.target - g.saved)} to go',
                    ),
                    if (g.deadline != null)
                      Text(
                        '${!g.complete && g.deadline!.isBefore(day) ? "Overdue" : "Deadline"} · ${date.format(g.deadline!)}',
                        style: text.bodySmall,
                      ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: () => edit(g),
                        child: const Text('Update progress'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
      () => ref.invalidate(provider),
    );
  }
}
