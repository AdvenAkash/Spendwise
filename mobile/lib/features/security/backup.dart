import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart' show TableUpdate;
import 'package:drift/native.dart';
import 'package:timezone/data/latest.dart' as zones;
import 'package:timezone/timezone.dart' as tz;

import '../../core/database/database.dart';
import '../../core/database/defaults.dart';
import '../../core/money.dart';
import '../planning/domain/debt.dart';
import '../planning/domain/wealth.dart';
import '../settings/domain/expense_schedule.dart';
import '../transactions/domain/extras.dart';

const tables = [
  'profiles',
  'preferences',
  'privacy',
  'accounts',
  'categories',
  'recurring_rules',
  'transactions',
  'entry_tags',
  'budgets',
  'budget_receipts',
  'expense_reminders',
  'favourite_categories',
  'entry_templates',
  'savings_goals',
  'rule_details',
  'finance_items',
];
typedef Snapshot = Map<String, List<Map<String, dynamic>>>;
const maxBackupBytes = 32 * 1024 * 1024;
const _magic = 'SPENDWISE-1:';

Future<({Uint8List bytes, String key})> seal(Snapshot data) async {
  final cipher = AesGcm.with256bits();
  final key = await cipher.newSecretKey();
  final payload = utf8.encode(jsonEncode({'schema': 8, 'data': data}));
  if (payload.length + 64 > maxBackupBytes) {
    throw const FormatException('Backup exceeds 32 MB.');
  }
  final box = await cipher.encrypt(
    payload,
    secretKey: key,
    aad: utf8.encode(_magic),
  );
  return (
    bytes: Uint8List.fromList([...utf8.encode(_magic), ...box.concatenation()]),
    key: base64Url.encode(await key.extractBytes()),
  );
}

Future<Snapshot> unseal((Uint8List, String) input) async {
  try {
    final (bytes, password) = input;
    if (bytes.length > maxBackupBytes ||
        ascii.decode(bytes.sublist(0, _magic.length)) != _magic) {
      throw const FormatException();
    }
    final box = SecretBox.fromConcatenation(
      bytes.sublist(_magic.length),
      nonceLength: 12,
      macLength: 16,
    );
    final plain = await AesGcm.with256bits().decrypt(
      box,
      secretKey: SecretKey(base64Url.decode(password.trim())),
      aad: utf8.encode(_magic),
    );
    final decoded = jsonDecode(utf8.decode(plain));
    final version = decoded['schema'];
    if (version is! int || version < 5 || version > 8) {
      throw const FormatException();
    }
    return {
      for (final name in tables)
        name:
            version < 8 && name == 'finance_items' ||
                version < 7 &&
                    (name == 'savings_goals' || name == 'rule_details') ||
                version == 5 &&
                    (name == 'favourite_categories' ||
                        name == 'entry_templates')
            ? <Map<String, dynamic>>[]
            : (decoded['data'][name] as List).cast<Map<String, dynamic>>(),
    };
  } catch (_) {
    throw const FormatException('Incorrect recovery key or invalid backup.');
  }
}

Future<Snapshot> snapshot(AppDatabase db) => db.transaction(
  () async => {
    for (final name in tables)
      name: [
        for (final row in await db.customSelect('SELECT * FROM $name').get())
          row.data,
      ],
  },
);

Future<void> validateSnapshot(Snapshot data, AppDatabase scratch) async {
  await restore(scratch, data);
}

// Decrypt and exercise the complete restore on a disposable database off the UI isolate.
Future<Snapshot> previewBackup((Uint8List, String) input) async {
  final data = await unseal(input);
  zones.initializeTimeZones();
  if (data['profiles']!.length != 1 ||
      !tz.timeZoneDatabase.locations.containsKey(
        data['profiles']!.single['timezone'],
      )) {
    throw const FormatException('Invalid backup profile or time zone.');
  }
  final scratch = AppDatabase(NativeDatabase.memory());
  try {
    await validateSnapshot(data, scratch);
    return data;
  } finally {
    await scratch.close();
  }
}

Future<void> restore(AppDatabase db, Snapshot data) => db.transaction(() async {
  if (data['profiles']?.length != 1 ||
      data['preferences']?.length != 1 ||
      data['privacy']?.length != 1) {
    throw const FormatException('Expected one profile in the backup.');
  }
  final owner = data['profiles']!.single;
  if (owner['id'] != data['preferences']!.single['profile_id'] ||
      owner['id'] != data['privacy']!.single['profile_id'] ||
      !const ['en-IN', 'en-US', 'en-GB'].contains(owner['locale']) ||
      !Currency.values.any((c) => c.code == owner['default_currency'])) {
    throw const FormatException('Invalid profile settings.');
  }
  for (final row in data['expense_reminders']!) {
    ExpenseSchedule(
      row['enabled'] == 1,
      (row['minutes'] as String).split(',').map(int.parse),
    );
  }
  for (final name in [
    'sync_state',
    'accounts',
    'transactions',
    'finance_items',
    'savings_goals',
    'budgets',
    'recurring_rules',
  ]) {
    if ((await db.customSelect('SELECT 1 FROM $name LIMIT 1').get())
        .isNotEmpty) {
      throw const FormatException(
        'Restore requires an empty, unlinked ledger.',
      );
    }
  }
  final categories = await db.select(db.categories).get();
  if (categories.length != expenseNames.length + incomeNames.length ||
      categories.any(
        (c) =>
            c.isArchived || ![...expenseNames, ...incomeNames].contains(c.name),
      )) {
    throw const FormatException(
      'Restore requires the original default categories.',
    );
  }
  for (final item in data['finance_items']!) {
    final payload = jsonDecode(item['payload']) as Map<String, dynamic>;
    switch (item['kind']) {
      case 'debt':
        Debt.read(payload);
      case 'holding':
        Holding.read(payload);
      case 'cycle':
        CardCycle.read(payload);
      case String kind when kind.startsWith('split/'):
        Split.read(payload);
      case String kind when kind.startsWith('receipt/'):
        Receipt.read(payload);
      default:
        throw const FormatException('Unsupported finance record.');
    }
  }
  for (final name in tables.reversed) {
    await db.customStatement('DELETE FROM $name');
  }
  for (final name in tables) {
    final columns = (await db.customSelect('PRAGMA table_info($name)').get())
        .map((r) => r.read<String>('name'))
        .toList();
    final sql =
        'INSERT INTO $name (${columns.join(",")}) VALUES (${List.filled(columns.length, "?").join(",")})';
    final rows = data[name]!;
    // Bound messages to the Drift worker and retain one outer rollback boundary.
    for (var i = 0; i < rows.length; i += 250) {
      final end = i + 250 < rows.length ? i + 250 : rows.length;
      await db.batch((batch) {
        for (var j = i; j < end; j++) {
          final row = rows[j];
          if (row.length != columns.length || !columns.every(row.containsKey)) {
            throw const FormatException('Invalid backup columns.');
          }
          batch.customStatement(sql, [for (final c in columns) row[c]]);
        }
      });
    }
  }
  if ((await db.customSelect('PRAGMA foreign_key_check').get()).isNotEmpty) {
    throw const FormatException('Invalid record links.');
  }
  db.notifyUpdates({
    for (final table in db.allTables) TableUpdate(table.actualTableName),
  });
});
