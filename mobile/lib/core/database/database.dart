import 'dart:isolate';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'cipher.dart';
import 'defaults.dart';
import 'sync_schema.dart';
part 'database.g.dart';

@DriftDatabase(include: {'schema.drift'})
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  factory AppDatabase.local([String profile = '']) => AppDatabase(
    LazyDatabase(() async {
      final directory = await getApplicationSupportDirectory();
      if (profile.isNotEmpty && !RegExp(r'^[a-f0-9-]{36}$').hasMatch(profile)) {
        throw StateError('Invalid profile');
      }
      final suffix = profile.isEmpty ? '' : '-$profile';
      final file = File('${directory.path}/spendwise$suffix.sqlite');
      final key = await ledgerKey(profile, file);
      await Isolate.run(() => migrateLedger(file.path, key));
      return NativeDatabase.createInBackground(
        file,
        setup: (db) => unlockLedger(db, key),
      );
    }),
  );

  @override
  int get schemaVersion => 8;

  Future<void> _financeSchema() =>
      customStatement('''CREATE TABLE IF NOT EXISTS finance_items(
 id TEXT PRIMARY KEY NOT NULL,
 user_id TEXT NOT NULL REFERENCES profiles(id),
 currency TEXT NOT NULL,
 kind TEXT NOT NULL,
 payload TEXT NOT NULL,
 revision INTEGER NOT NULL DEFAULT 1 CHECK(revision>0)
 )''');

  Future<void> _planningSchema() async {
    await customStatement('''CREATE TABLE IF NOT EXISTS savings_goals(
      id TEXT PRIMARY KEY NOT NULL,
      user_id TEXT NOT NULL REFERENCES profiles(id),
      currency TEXT NOT NULL,
      name TEXT NOT NULL CHECK(length(trim(name)) BETWEEN 1 AND 50),
      target INTEGER NOT NULL CHECK(typeof(target)='integer' AND target>0),
      saved INTEGER NOT NULL CHECK(typeof(saved)='integer' AND saved>=0),
      deadline TEXT CHECK(deadline IS NULL OR (date(deadline,'+0 days') IS deadline AND deadline BETWEEN '1900-01-01' AND '2200-12-31'))
    )''');
    await customStatement('''CREATE TABLE IF NOT EXISTS rule_details(
      rule_id TEXT PRIMARY KEY NOT NULL REFERENCES recurring_rules(id) ON DELETE CASCADE,
      label TEXT NOT NULL CHECK(length(label)<=50),
      subscription INTEGER NOT NULL CHECK(subscription IN (0,1)),
      lead_days INTEGER NOT NULL CHECK(lead_days IN (0,1,3,7))
    )''');
  }

  Future<void> _quickEntrySchema() async {
    await customStatement(
      '''CREATE TABLE IF NOT EXISTS favourite_categories(
      category_id TEXT PRIMARY KEY NOT NULL REFERENCES categories(id) ON DELETE CASCADE)''',
    );
    await customStatement('''CREATE TABLE IF NOT EXISTS entry_templates(
      id TEXT PRIMARY KEY NOT NULL,
      user_id TEXT NOT NULL REFERENCES profiles(id),
      name TEXT NOT NULL COLLATE NOCASE CHECK(length(trim(name)) BETWEEN 1 AND 50),
      account_id TEXT NOT NULL, destination_account_id TEXT, category_id TEXT,
      transaction_type TEXT NOT NULL CHECK(transaction_type IN ('expense','income','transfer')),
      amount_minor INTEGER NOT NULL CHECK(typeof(amount_minor)='integer' AND amount_minor>0),
      currency TEXT NOT NULL, title TEXT NOT NULL, notes TEXT NOT NULL, payment_method TEXT NOT NULL,
      tags TEXT NOT NULL,
      CHECK((transaction_type='transfer' AND destination_account_id IS NOT NULL AND
        destination_account_id<>account_id AND category_id IS NULL) OR
        (transaction_type<>'transfer' AND destination_account_id IS NULL)),
      UNIQUE(user_id,currency,name),
      FOREIGN KEY(user_id,account_id,currency) REFERENCES accounts(user_id,id,currency),
      FOREIGN KEY(user_id,destination_account_id,currency) REFERENCES accounts(user_id,id,currency),
      FOREIGN KEY(user_id,category_id,transaction_type) REFERENCES categories(user_id,id,transaction_type)
    )''');
  }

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
    onCreate: (m) => transaction(() async {
      // Earlier builds could stop before Drift recorded the schema version.
      final existing = await customSelect(
        "SELECT name FROM sqlite_master WHERE type IN ('table','index')",
      ).map((row) => row.read<String>('name')).get();
      for (final entity in allSchemaEntities) {
        if (!existing.contains(entity.entityName)) await m.create(entity);
      }
      final owner = await select(profiles).getSingleOrNull();
      final id = owner?.id ?? const Uuid().v4();
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      if (owner == null) {
        await customStatement(
          'INSERT INTO profiles(id,created_at,updated_at) VALUES(?,?,?)',
          [id, now, now],
        );
      }
      await customStatement(
        'INSERT OR IGNORE INTO preferences(singleton,profile_id) VALUES(1,?)',
        [id],
      );
      await _seed();
      await createSyncSchema(this);
      await _quickEntrySchema();
      await _planningSchema();
      await _financeSchema();
      await customStatement('PRAGMA user_version=$schemaVersion');
    }),
    onUpgrade: (m, from, to) async {
      if (from < 1 || from > 7 || to != 8) {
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
        if (from < 5) await m.createTable(expenseReminders);
        if (from < 6) await _quickEntrySchema();
        if (from < 7) await _planningSchema();
        await _financeSchema();
        await customStatement('PRAGMA user_version=$schemaVersion');
      });
    },
    beforeOpen: (_) async {
      await customStatement('PRAGMA foreign_keys = ON');
      // Derived indexes also apply to existing v8 ledgers without changing the backup format.
      await customStatement(
        'CREATE INDEX IF NOT EXISTS ledger_recency ON transactions(user_id,currency,created_at) WHERE deleted_at IS NULL',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS finance_scope ON finance_items(user_id,currency,kind)',
      );
    },
  );
}
