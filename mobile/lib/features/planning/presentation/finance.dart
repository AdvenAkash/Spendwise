import 'package:flutter/material.dart';
import '../../ledger/presentation/common.dart';
import '../../settings/presentation/providers.dart' show databaseProvider;
import '../data/finance_store.dart';
export '../data/finance_store.dart' show Item;

final financeStore = Provider(
  (ref) => FinanceStore(ref.watch(databaseProvider)),
);
final itemsProvider = FutureProvider.autoDispose
    .family<List<Item>, (Book, String)>(
      (ref, key) => ref.watch(financeStore).list(key.$1, key.$2),
      retry: (_, _) => null,
    );
Future<void> writeItem(
  WidgetRef ref,
  Book b,
  String kind,
  Item? old,
  Map<String, dynamic>? data,
) async {
  await ref.read(financeStore).write(b, kind, old, data);
  if (ref.context.mounted) ref.invalidate(itemsProvider((b, kind)));
}

Future<void> confirmAction(
  BuildContext context,
  String message,
  String action,
  Future<void> Function() work,
) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(action),
        ),
      ],
    ),
  );
  if (ok == true && context.mounted) await attempt(context, work);
}
