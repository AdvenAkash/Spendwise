import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'defaults.dart';
import 'sync_schema.dart';
part 'database.g.dart';

@DriftDatabase(include: {'schema.drift'})
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  factory AppDatabase.local() => AppDatabase(
    LazyDatabase(() async {
      final directory = await getApplicationSupportDirectory();
      return NativeDatabase.createInBackground(
        File('${directory.path}/spendwise.sqlite'),
      );
    }),
  );

  @override
  int get schemaVersion => 5;

  Future<void> _seed() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final profile in await select(profiles).get()) {
      await customStatement(
        'INSERT OR IGNORE INTO privacy(profile_id) VALUES(?)',
        [profile.id],
      );
      var i = 0;
      for (final name in [...expenseNames, ...incomeNames]) {
        await customStatement(
          'INSERT OR IGNORE INTO categories(id,user_id,name,transaction_type,icon,color,sort_order,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?,?)',
          [
            const Uuid().v4(),
            profile.id,
            name,
            i < expenseNames.length ? 'expense' : 'income',
            markers[i],
            tones[i % tones.length],
            i,
            now,
            now,
          ],
        );
        i++;
      }
    }
  }

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      final id = const Uuid().v4();
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await customStatement(
        'INSERT INTO profiles(id,created_at,updated_at) VALUES(?,?,?)',
        [id, now, now],
      );
      await customStatement(
        'INSERT INTO preferences(singleton,profile_id) VALUES(1,?)',
        [id],
      );
      await _seed();
      await createSyncSchema(this);
    },
    onUpgrade: (m, from, to) async {
      if (from < 1 || from > 4 || to != 5) {
        throw StateError('Unsupported database version');
      }
      await transaction(() async {
        if (from == 1) {
          await m.createTable(entryTags);
          await m.createIndex(tagLookup);
          await m.createTable(privacy);
          await _seed();
        }
        if (from < 3) {
          await m.addColumn(budgets, budgets.thresholds);
          await m.addColumn(recurringRules, recurringRules.reminder);
          await m.createTable(budgetReceipts);
        }
        if (from < 4) await createSyncSchema(this);
        await m.createTable(expenseReminders);
      });
    },
    beforeOpen: (_) async => customStatement('PRAGMA foreign_keys = ON'),
  );
}
