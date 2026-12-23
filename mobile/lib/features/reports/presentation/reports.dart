import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import '../../../core/widgets/surfaces.dart';
import '../../analytics/domain/report.dart' show Window, Period;
import '../../ledger/presentation/common.dart';
import '../../settings/presentation/providers.dart' show databaseProvider;
import '../data/export_files.dart';
import '../data/import_store.dart';
import '../domain/export_data.dart';
import '../domain/import_data.dart';

final importStore = Provider(
  (ref) => ImportStore(ref.watch(databaseProvider), ref.watch(ledgerProvider)),
);

void reports(BuildContext context) => Navigator.push(
  context,
  MaterialPageRoute<void>(builder: (_) => const Reports()),
);

class Reports extends ConsumerWidget {
  const Reports({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = bookProvider(null);
    return Scaffold(
      appBar: AppBar(title: const Text('Reports & import')),
      body: SafeArea(
        child: result(ref.watch(p), (book) {
          if (book.hidden) {
            return Center(
              child: FilledButton(
                onPressed: () => attempt(
                  context,
                  () => ref.read(ledgerProvider).hide(false),
                ),
                child: const Text('Show amounts to continue'),
              ),
            );
          }
          return DefaultTabController(
            length: 2,
            child: Column(
              children: [
                const TabBar(
                  tabs: [
                    Tab(text: 'Export'),
                    Tab(text: 'Import CSV'),
                  ],
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      ExportScreen(book, key: ValueKey(book.currency)),
                      ImportScreen(
                        book,
                        key: ValueKey(('import', book.currency)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }, () => ref.invalidate(p)),
      ),
    );
  }
}

Widget preview(Book b, List<LedgerEntry> entries) => SizedBox(
  height: entries.length < 3 ? entries.length * 100.0 : 300,
  child: ListView.builder(
    itemCount: entries.length,
    itemBuilder: (ctx, i) {
      final e = entries[i];
      return ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(
          '${kinds[e.kind]} · ${b.format(BigInt.from(e.amount.minor))}',
        ),
        subtitle: Text(
          '${DateFormat.yMMMd(b.locale).format(b.local(e.occurredAt))} · ${b.accountName(e.accountId)} · ${b.category(e.categoryId)?.name ?? b.accountName(e.destinationId)}\n${e.title}',
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
        ),
      );
    },
  ),
);

typedef PreviewInput = ({
  Book book,
  List<LedgerEntry> entries,
  DateTime start,
  DateTime end,
});
ExportData prepareExport(PreviewInput input) => ExportData(
  input.book,
  input.entries,
  Window.resolve(
    Period.custom,
    input.start,
    first: input.start,
    last: input.end,
  ),
);
final exportPreviewProvider = FutureProvider.autoDispose
    .family<ExportData, PreviewInput>(
      (ref, input) => input.entries.length < 500
          ? prepareExport(input)
          : compute(prepareExport, input),
    );

class ExportScreen extends ConsumerStatefulWidget {
  const ExportScreen(this.book, {super.key});
  final Book book;
  @override
  ConsumerState<ExportScreen> createState() => _ExportState();
}

class _ExportState extends ConsumerState<ExportScreen> {
  String account = '', category = '', kind = '';
  Format format = Format.csv;
  late DateTimeRange dates = DateTimeRange(
    start: DateTime(widget.book.month.year, widget.book.month.month),
    end: DateTime(widget.book.month.year, widget.book.month.month + 1, 0),
  );
  late HistoryQuery query = makeQuery();
  bool busy = false;
  Window get window => Window.resolve(
    Period.custom,
    dates.start,
    first: dates.start,
    last: dates.end,
  );
  HistoryQuery makeQuery() => HistoryQuery(
    start: window.instant(widget.book, window.start),
    end: window.instant(widget.book, window.end),
    account: account.isEmpty ? null : account,
    category: category.isEmpty ? null : category,
    kind: kind.isEmpty ? null : EntryKind.values.byName(kind),
    limit: -1,
  );
  void change(VoidCallback modify) => setState(() {
    modify();
    query = makeQuery();
  });
  Future<void> deliver(ExportData data, bool share) async {
    if (busy) return;
    setState(() => busy = true);
    final selected = format;
    try {
      final font = selected == Format.pdf
          ? await rootBundle.load('assets/roboto-regular.ttf')
          : null;
      final bytes = await compute(renderFile, (
        data: data,
        format: selected,
        font: font,
      ));
      if (!mounted) return;
      final filename = '${data.name}.${selected.name}';
      if (share) {
        final result = await SharePlus.instance.share(
          ShareParams(
            files: [XFile.fromData(bytes, mimeType: selected.mime)],
            fileNameOverrides: [filename],
          ),
        );
        if (result.status == ShareResultStatus.unavailable) {
          throw const FormatException('No sharing service is available.');
        }
      } else {
        final path = await FilePicker.saveFile(
          mimeType: selected.mime,
          dialogTitle: 'Save report',
          fileName: filename,
          bytes: bytes,
        );
        if (path != null && mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('Report saved')));
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Report could not be delivered. Check storage and try again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.book;
    final date = DateFormat.yMMMd(b.locale);
    final provider = historyProvider(query);
    return AbsorbPointer(
      absorbing: busy,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          OutlinedButton.icon(
            icon: const Icon(Icons.date_range),
            label: Text(
              '${date.format(dates.start)} – ${date.format(dates.end)}',
            ),
            onPressed: () async {
              final d = await showDateRangePicker(
                context: context,
                firstDate: DateTime(1900),
                lastDate: DateTime(2200, 12, 31),
                initialDateRange: dates,
              );
              if (mounted && d != null) change(() => dates = d);
            },
          ),
          const SizedBox(height: 12),
          pick('Account', account, {
            '': 'All accounts',
            for (final a in b.accounts) a.id: a.name,
          }, (v) => change(() => account = v)),
          const SizedBox(height: 12),
          pick('Category', category, {
            '': 'All categories',
            for (final c in b.categories) c.id: '${c.name} · ${c.kind.name}',
          }, (v) => change(() => category = v)),
          const SizedBox(height: 12),
          pick('Transaction type', kind, {
            '': 'All types',
            for (final k in kinds.entries) k.key.name: k.value,
          }, (v) => change(() => kind = v)),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              for (final f in Format.values)
                ChoiceChip(
                  label: Text(f.name.toUpperCase()),
                  selected: format == f,
                  onSelected: (_) => setState(() => format = f),
                ),
            ],
          ),
          const SizedBox(height: 16),
          result(ref.watch(provider), (entries) {
            if (entries.isEmpty) {
              return const EmptyPanel(
                Icons.description_outlined,
                'No matching entries',
                'Change the filters or dates to preview a report.',
              );
            }
            final previewProvider = exportPreviewProvider((
              book: b,
              entries: entries,
              start: dates.start,
              end: dates.end,
            ));
            return result(ref.watch(previewProvider), (data) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Preview · ${entries.length} transactions',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text('Income  ${b.format(data.report.income)}'),
                        Text('Expenses  ${b.format(data.report.expenses)}'),
                        Text('Net  ${b.format(data.report.net)}'),
                        preview(b, entries),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'The file contains financial details. Choose a trusted destination.',
                  ),
                  if (busy)
                    const LinearProgressIndicator()
                  else
                    Wrap(
                      spacing: 12,
                      children: [
                        FilledButton.icon(
                          icon: const Icon(Icons.download_outlined),
                          onPressed: () => deliver(data, false),
                          label: const Text('Save file'),
                        ),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.share_outlined),
                          onPressed: () => deliver(data, true),
                          label: const Text('Share'),
                        ),
                      ],
                    ),
                ],
              );
            }, () => ref.invalidate(previewProvider));
          }, () => ref.invalidate(provider)),
        ],
      ),
    );
  }
}

class ImportScreen extends ConsumerStatefulWidget {
  const ImportScreen(this.book, {super.key});
  final Book book;
  @override
  ConsumerState<ImportScreen> createState() => _ImportState();
}

class _ImportState extends ConsumerState<ImportScreen> {
  CsvSource? source;
  Map<String, int> mapping = {};
  ImportPreview? batch;
  bool busy = false;
  String message = '';
  Future<void> run(Future<void> Function() work) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = '';
    });
    try {
      await work();
    } on FormatException catch (e) {
      message = e.source == null
          ? e.message
          : 'Invalid CSV. Use UTF-8 and comma-separated fields.';
    } catch (_) {
      message = 'Could not process this file. Check its format and try again.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> choose() => run(() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['csv'],
    );
    if (file == null) return;
    final Uint8List bytes = await file.readAsBytes();
    source = await compute(CsvSource.parse, bytes);
    mapping = source!.autoMap();
    batch = null;
  });
  Future<void> validate() => run(() async {
    final current = widget.book;
    final existing = await ref.read(importStore).existing();
    batch = await compute(ImportPreview.build, (
      book: current,
      source: source!,
      mapping: mapping,
      existing: existing,
    ));
  });
  Future<void> save() => run(() async {
    final rows = batch!;
    await ref.read(importStore).commit(rows);
    message = 'Imported ${rows.entries.length} transactions.';
    source = null;
    batch = null;
  });
  @override
  Widget build(BuildContext context) {
    final csv = source;
    final check = batch;
    return AbsorbPointer(
      absorbing: busy,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Use a UTF-8 CSV with column headings. Dates use YYYY-MM-DD or ISO timestamps. Match existing account and category names. Amounts must be positive.',
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.upload_file),
            onPressed: choose,
            label: const Text('Choose CSV'),
          ),
          if (busy) const LinearProgressIndicator(),
          if (csv != null) ...[
            Text(
              'Match columns · ${csv.rows.length} rows',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            for (final h in headers)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: pick(
                  h,
                  mapping[h],
                  {
                    -1: 'Unmapped',
                    for (final (i, c) in csv.columns.indexed)
                      i: '${i + 1} · $c',
                  },
                  (v) => setState(() {
                    mapping[h] = v;
                    batch = null;
                  }),
                ),
              ),
            const SizedBox(height: 16),
            FilledButton.tonal(
              onPressed: validate,
              child: const Text('Preview import'),
            ),
          ],
          if (message.isNotEmpty) Text(message),
          if (check != null) ...[
            Text(
              '${check.entries.length} valid · ${check.duplicates} duplicates · ${check.errors.length} errors',
            ),
            if (check.errors.isNotEmpty)
              SizedBox(
                height: 140,
                child: ListView.builder(
                  itemCount: check.errors.length,
                  itemBuilder: (_, i) => Text(check.errors[i]),
                ),
              ),
            if (check.entries.isNotEmpty) ...[
              preview(widget.book, check.entries),
              FilledButton(
                onPressed: save,
                child: Text('Import ${check.entries.length} valid rows'),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
