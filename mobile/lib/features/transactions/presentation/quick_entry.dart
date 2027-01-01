import 'package:flutter/material.dart';
import '../../ledger/presentation/common.dart';
import '../domain/calculator.dart';

Future<String?> calculator(
  BuildContext context,
  String amount,
  Currency currency,
) {
  var expression = RegExp(r'^\d*\.?\d*$').hasMatch(amount) ? amount : '';
  return showModalBottomSheet<String>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => StatefulBuilder(
      builder: (ctx, refresh) {
        String? answer;
        String? error;
        try {
          final result = calculateAmount(expression, currency);
          answer = decimal(BigInt.from(result.minor), currency);
        } on FormatException catch (e) {
          error = e.message;
        }
        void press(String key) => refresh(() {
          if (key == 'AC') {
            expression = '';
            return;
          }
          if (key == '⌫') {
            if (expression.isNotEmpty) {
              expression = expression.substring(0, expression.length - 1);
            }
            return;
          }
          if (expression.length >= 80) return;
          const operators = '−+×÷';
          final last = expression.split(RegExp('[−+×÷]')).last;
          if (operators.contains(key) && last.isEmpty) {
            if (expression.isNotEmpty) {
              expression = expression.substring(0, expression.length - 1) + key;
            }
            return;
          }
          if (key == '.' && last.contains('.')) return;
          expression += key == '.' && last.isEmpty ? '0.' : key;
        });
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Calculator · ${currency.code}',
                        style: Theme.of(ctx).textTheme.titleMedium,
                      ),
                    ),
                    TextButton(
                      onPressed: () => press('AC'),
                      child: const Text('AC'),
                    ),
                    IconButton(
                      tooltip: 'Backspace',
                      icon: const Icon(Icons.backspace_outlined),
                      onPressed: () => press('⌫'),
                    ),
                  ],
                ),
                Text(
                  expression.isEmpty ? '0' : expression,
                  textAlign: TextAlign.end,
                  style: Theme.of(ctx).textTheme.headlineSmall,
                ),
                Text(
                  answer == null
                      ? (expression.isEmpty ? '' : error ?? '')
                      : '= $answer',
                  textAlign: TextAlign.end,
                ),
                const SizedBox(height: 12),
                for (final row in ['789÷', '456×', '123−', '0.+'])
                  Row(
                    children: [
                      for (final key in row.split(''))
                        Expanded(
                          flex: key == '0' ? 2 : 1,
                          child: Padding(
                            padding: const EdgeInsets.all(3),
                            child: FilledButton.tonal(
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(0, 50),
                                padding: EdgeInsets.zero,
                                foregroundColor: '−+×÷'.contains(key)
                                    ? Theme.of(ctx).colorScheme.primary
                                    : null,
                                textStyle: const TextStyle(fontSize: 21),
                              ),
                              onPressed: () => press(key),
                              child: Text(key),
                            ),
                          ),
                        ),
                    ],
                  ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: answer == null
                      ? null
                      : () => Navigator.pop(ctx, answer),
                  child: const Text('Use amount'),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

Future<bool?> saveAsTemplate(
  BuildContext context,
  Ledger ledger,
  LedgerEntry entry,
) {
  var name = '';
  return editor(
    context,
    'Save as template',
    (ctx, refresh) => [
      field('Template name', name, (value) => name = value, focus: true),
      const Text(
        'Includes the amount and details. Each use starts a new transaction dated today.',
      ),
    ],
    () => ledger.saveTemplate(name, entry),
  );
}

Future<LedgerEntry?> chooseTemplate(
  BuildContext context,
  Ledger ledger,
  Book book,
) async {
  final items = await ledger.templates();
  if (!context.mounted) return null;
  final active = book.accounts
      .where((a) => !a.archived)
      .map((a) => a.id)
      .toSet();
  bool available(LedgerEntry e) =>
      active.contains(e.accountId) &&
      (e.destinationId == null || active.contains(e.destinationId)) &&
      (e.categoryId == null || book.category(e.categoryId)?.archived == false);
  return showModalBottomSheet<LedgerEntry>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => StatefulBuilder(
      builder: (ctx, refresh) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          children: [
            Text('Templates', style: Theme.of(ctx).textTheme.titleLarge),
            if (items.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 18),
                child: Text(
                  'Open a transaction’s ⋮ menu and choose Save as template.',
                ),
              ),
            for (final item in items)
              ListTile(
                leading: badge(book.category(item.entry.categoryId)),
                title: Text(item.name),
                subtitle: Text(
                  available(item.entry)
                      ? '${kinds[item.entry.kind]} · ${book.accountName(item.entry.accountId)} · ${book.format(BigInt.from(item.entry.amount.minor))}'
                      : 'Restore the archived account or category first.',
                ),
                onTap: available(item.entry)
                    ? () => Navigator.pop(ctx, item.entry)
                    : null,
                trailing: IconButton(
                  tooltip: 'Remove template',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    final ok = await showDialog<bool>(
                      context: ctx,
                      builder: (d) => AlertDialog(
                        title: Text('Remove ${item.name}?'),
                        content: const Text(
                          'Your transactions will stay unchanged.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(d),
                            child: const Text('Cancel'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(d, true),
                            child: const Text('Remove'),
                          ),
                        ],
                      ),
                    );
                    if (ok == true && ctx.mounted) {
                      await attempt(ctx, () async {
                        await ledger.removeTemplate(item.id);
                        if (ctx.mounted) refresh(() => items.remove(item));
                      });
                    }
                  },
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
