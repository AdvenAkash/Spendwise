import '../../../core/database/database.dart' show AppDatabase;
import '../../ledger/domain/book.dart';
import '../domain/import_data.dart';

class ImportStore {
  ImportStore(this.db, this.ledger);
  final AppDatabase db;
  final Ledger ledger;
  Future<List<LedgerEntry>> existing() =>
      ledger.history(const HistoryQuery(limit: -1)).first;
  Future<void> commit(ImportPreview preview) => db.transaction(() async {
    final known = (await existing()).map(fingerprint).toSet();
    for (final entry in preview.entries) {
      if (!known.add(fingerprint(entry))) {
        throw const FormatException('Ledger changed. Preview this file again.');
      }
      await ledger.save(entry);
    }
  });
}
