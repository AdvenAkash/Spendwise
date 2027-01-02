import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide Split;
import '../../../core/widgets/surfaces.dart';
import '../../ledger/presentation/common.dart';
import '../../planning/presentation/finance.dart';
import '../domain/extras.dart';

class EntryExtras extends ConsumerWidget {
  const EntryExtras(this.b, this.entry, {super.key});
  final Book b;
  final LedgerEntry entry;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final splitKey = 'split/${entry.id}', receiptKey = 'receipt/${entry.id}';
    final splits = itemsProvider((b, splitKey)),
        receipts = itemsProvider((b, receiptKey));
    final text = Theme.of(context).textTheme;
    String money(int n) => b.format(BigInt.from(n));
    Widget splitCard(Item? row) {
      final split = row == null ? null : Split.read(row.data);
      void configure() {
        var names = split?.people.join(', ') ?? '';
        editor(
          context,
          'Split equally',
          (_, _) => [
            Text(
              'You paid ${money(entry.amount.minor)}. Include everyone else below. You are added automatically.',
            ),
            field(
              'Names separated by commas',
              names,
              (v) => names = v,
              length: 400,
            ),
            const Text(
              'Remainders go to you first, then in list order. Saving resets settlement marks. Record repayments separately.',
            ),
          ],
          () async {
            final next = Split(
              entry.amount.minor,
              names.split(',').map((s) => s.trim()).toList(),
              {},
            );
            await writeItem(ref, b, splitKey, row, next.toJson());
          },
        );
      }

      return Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Shared expense', style: text.titleLarge),
            if (split != null) ...[
              if (split.amount != entry.amount.minor)
                const Text(
                  'The transaction amount changed. Edit the split to recalculate.',
                ),
              Text('Your share · ${money(split.share(0))}'),
              Text('Still owed to you · ${money(split.pending)}'),
              for (final (i, name) in split.people.indexed)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(name),
                  subtitle: Text(
                    '${money(split.share(i + 1))} · ${split.paid.contains(name) ? "Settled" : "Unpaid"}',
                  ),
                  value: split.paid.contains(name),
                  onChanged: (checked) => attempt(context, () async {
                    final paid = {...split.paid};
                    if (checked == true) {
                      paid.add(name);
                    } else {
                      paid.remove(name);
                    }
                    await writeItem(
                      ref,
                      b,
                      splitKey,
                      row,
                      Split(split.amount, split.people, paid).toJson(),
                    );
                  }),
                ),
            ],
            OutlinedButton(
              onPressed: configure,
              child: Text(split == null ? 'Split expense' : 'Edit split'),
            ),
            if (row != null)
              TextButton(
                onPressed: () => confirmAction(
                  context,
                  'Remove split and settlement history?',
                  'Remove',
                  () => writeItem(ref, b, splitKey, row, null),
                ),
                child: const Text('Remove split'),
              ),
          ],
        ),
      );
    }

    Widget receiptCard(Item? row) {
      final receipt = row == null ? null : Receipt.read(row.data);
      Future<void> attach() async {
        final file = await FilePicker.pickFile(
          type: FileType.custom,
          allowedExtensions: ['jpg', 'jpeg', 'png', 'pdf'],
        );
        if (file == null) return;
        if ((await file.length() ?? Receipt.maxSize + 1) > Receipt.maxSize) {
          throw const FormatException('Choose a file up to 2 MiB.');
        }
        final next = Receipt(await file.readAsBytes());
        if (context.mounted) {
          await writeItem(ref, b, receiptKey, row, next.toJson());
        }
      }

      return Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Receipt', style: text.titleLarge),
            if (receipt == null)
              const Text(
                'JPEG, PNG or PDF up to 2 MiB. Stored in this ledger and its encrypted backup.',
              )
            else ...[
              if (receipt.extension != 'pdf')
                Image.memory(
                  receipt.bytes,
                  cacheWidth: 900,
                  height: 260,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const Text('Preview unavailable'),
                ),
              Text(
                '${receipt.extension.toUpperCase()} · ${(receipt.bytes.length + 1023) ~/ 1024} KiB',
              ),
              OutlinedButton(
                onPressed: () => confirmAction(
                  context,
                  'Save an unencrypted copy outside Spendwise?',
                  'Save copy',
                  () async {
                    final path = await FilePicker.saveFile(
                      fileName: 'Receipt.${receipt.extension}',
                      bytes: receipt.bytes,
                      mimeType: receipt.extension == 'pdf'
                          ? 'application/pdf'
                          : receipt.extension == 'jpg'
                          ? 'image/jpeg'
                          : 'image/png',
                    );
                    if (path != null && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Receipt saved')),
                      );
                    }
                  },
                ),
                child: const Text('Save a copy'),
              ),
              TextButton(
                onPressed: () => confirmAction(
                  context,
                  'Remove this receipt?',
                  'Remove',
                  () => writeItem(ref, b, receiptKey, row, null),
                ),
                child: const Text('Remove receipt'),
              ),
            ],
            if (row == null)
              OutlinedButton.icon(
                onPressed: () => attempt(context, attach),
                icon: const Icon(Icons.attach_file),
                label: const Text('Attach receipt'),
              ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Transaction details')),
      body: SafeArea(
        child: b.hidden
            ? const Center(child: Text('Show amounts on Home to view details.'))
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text(
                    '${kinds[entry.kind]} · ${money(entry.amount.minor)}',
                    style: text.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  if (entry.kind == EntryKind.expense) ...[
                    result(
                      ref.watch(splits),
                      (rows) => splitCard(rows.firstOrNull),
                      () => ref.invalidate(splits),
                    ),
                    const SizedBox(height: 12),
                  ],
                  result(
                    ref.watch(receipts),
                    (rows) => receiptCard(rows.firstOrNull),
                    () => ref.invalidate(receipts),
                  ),
                ],
              ),
      ),
    );
  }
}
