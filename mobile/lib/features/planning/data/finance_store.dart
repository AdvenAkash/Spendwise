import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';
import '../../../core/database/database.dart';
import '../../ledger/domain/book.dart' show Book;

typedef Item = ({String id, int revision, Map<String, dynamic> data});

class FinanceStore {
  FinanceStore(this.db);
  final AppDatabase db;
  Future<String> get owner async =>
      (await db.select(db.preferences).getSingle()).profileId;
  Future<List<Item>> list(Book b, String kind) async {
    final rows = await db
        .customSelect(
          'SELECT id,revision,payload FROM finance_items WHERE user_id=? AND currency=? AND kind=? ORDER BY rowid DESC',
          variables: [
            Variable.withString(await owner),
            Variable.withString(b.currency.code),
            Variable.withString(kind),
          ],
        )
        .get();
    return [
      for (final r in rows)
        (
          id: r.read<String>('id'),
          revision: r.read<int>('revision'),
          data: jsonDecode(r.read<String>('payload')) as Map<String, dynamic>,
        ),
    ];
  }

  Future<void> write(
    Book b,
    String kind,
    Item? old,
    Map<String, dynamic>? data,
  ) => db.transaction(() async {
    final user = await owner;
    if (kind.startsWith('receipt/') && data != null) {
      final total = await db
          .customSelect(
            "SELECT COALESCE(SUM(length(payload)),0) AS size FROM finance_items WHERE kind LIKE 'receipt/%'",
          )
          .getSingle();
      if (total.read<int>('size') + jsonEncode(data).length >
          17 * 1024 * 1024) {
        throw const FormatException(
          'Receipt storage full. Save copies and remove older receipts first.',
        );
      }
    }
    if (old == null &&
        (kind.startsWith('receipt/') ||
            kind.startsWith('split/') ||
            kind == 'cycle')) {
      final rows = await list(b, kind);
      if (rows.any(
        (r) => kind != 'cycle' || r.data['account'] == data?['account'],
      )) {
        throw const FormatException('Already saved. Reopen this entry.');
      }
    }
    if (old == null) {
      if (data == null) throw const FormatException('Missing item.');
      await db.customStatement(
        'INSERT INTO finance_items(id,user_id,currency,kind,payload) VALUES(?,?,?,?,?)',
        [const Uuid().v4(), user, b.currency.code, kind, jsonEncode(data)],
      );
      return;
    }
    final command = data == null
        ? 'DELETE FROM finance_items'
        : 'UPDATE finance_items SET payload=?,revision=revision+1';
    final changed = await db.customUpdate(
      '$command WHERE id=? AND user_id=? AND currency=? AND kind=? AND revision=?',
      variables: [
        if (data != null) Variable.withString(jsonEncode(data)),
        Variable.withString(old.id),
        Variable.withString(user),
        Variable.withString(b.currency.code),
        Variable.withString(kind),
        Variable.withInt(old.revision),
      ],
    );
    if (changed != 1) {
      throw const FormatException(
        'This item changed. Reopen it and try again.',
      );
    }
  });
}
