import 'package:intl/date_symbol_data_local.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest.dart' as tz;
import '../../settings/presentation/providers.dart';
import '../data/local_ledger.dart';
import '../domain/book.dart';
export '../domain/book.dart';
export 'package:flutter_riverpod/flutter_riverpod.dart';

final ledgerProvider = Provider<Ledger>((ref) {
  initializeDateFormatting();
  tz.initializeTimeZones();
  return LocalLedger(ref.watch(databaseProvider));
});
final bookProvider = StreamProvider.autoDispose.family<Book, DateTime?>(
  (ref, month) => ref.watch(ledgerProvider).watch(month),
  retry: (_, _) => null,
);
final historyProvider = StreamProvider.autoDispose
    .family<List<LedgerEntry>, HistoryQuery>(
      (ref, q) => ref.watch(ledgerProvider).history(q),
      retry: (_, _) => null,
    );
