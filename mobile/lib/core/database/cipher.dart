import 'dart:io';
import 'dart:math';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sqlite3/sqlite3.dart';

// Android storage 10.0 caches the first preferences file opened by the engine.
// The profile index and every database key must use the original file.
const ledgerVault = FlutterSecureStorage(
  aOptions: AndroidOptions(
    resetOnError: false,
    sharedPreferencesName: 'spendwise_ledger',
  ),
);
Future<String> ledgerKey([String profile = '', File? existing]) async {
  const storage = ledgerVault;
  final name = profile.isEmpty ? 'database_key_v1' : 'database_key_v1_$profile';
  final stored = await storage.read(key: name);
  if (stored != null) return stored;
  // Never replace a missing vault key for an existing encrypted ledger.
  if (existing != null &&
      await existing.exists() &&
      await existing.length() > 0) {
    final header = await existing.open();
    try {
      if (String.fromCharCodes(await header.read(16)) !=
          'SQLite format 3\x00') {
        throw StateError('Existing ledger key unavailable');
      }
    } finally {
      await header.close();
    }
  }
  final random = Random.secure();
  final key = List.generate(
    32,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
  await storage.write(key: name, value: key);
  if (await storage.read(key: name) != key) throw StateError('Key unavailable');
  return key;
}

void unlockLedger(Database db, String key) {
  if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(key)) throw StateError('Invalid key');
  try {
    db.execute("PRAGMA key = \"x'$key'\"");
    if (db.select('PRAGMA cipher_version').isEmpty) {
      throw StateError('Missing SQLCipher');
    }
    db.select('SELECT count(*) FROM sqlite_master');
  } catch (_) {
    throw StateError('Cannot unlock ledger');
  }
}

// Run before Drift opens the file. Only replace the original after a
// complete export, verification and close on the same filesystem.
void migrateLedger(String path, String key) {
  final file = File(path);
  if (!file.existsSync() || file.lengthSync() == 0) return;
  final handle = file.openSync();
  try {
    if (String.fromCharCodes(handle.readSync(16)) != 'SQLite format 3\x00') {
      return;
    }
  } finally {
    handle.closeSync();
  }
  final stage = File('$path.cipher-stage');
  if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(key)) throw StateError('Invalid key');
  try {
    if (stage.existsSync()) stage.deleteSync();
    final db = sqlite3.open(path);
    try {
      if (db.select('PRAGMA cipher_version').isEmpty) {
        throw StateError('Missing cipher');
      }
      if (db.select('PRAGMA journal_mode=DELETE').single.values.first !=
          'delete') {
        throw StateError('Ledger busy');
      }
      final version =
          db.select('PRAGMA user_version').single.values.first as int;
      db.execute("ATTACH DATABASE ? AS secured KEY \"x'$key'\"", [stage.path]);
      db.select("SELECT sqlcipher_export('secured')");
      db.execute('PRAGMA secured.user_version=$version');
      for (final row in db.select(
        "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'",
      )) {
        final table = (row['name'] as String).replaceAll('"', '""');
        if (db
                .select(
                  'SELECT (SELECT count(*) FROM main."$table")=(SELECT count(*) FROM secured."$table")',
                )
                .single
                .values
                .first !=
            1) {
          throw StateError('Incomplete copy');
        }
      }
      db.execute('DETACH DATABASE secured');
    } finally {
      db.close();
    }
    final check = sqlite3.open(stage.path);
    try {
      unlockLedger(check, key);
      if (check.select('PRAGMA integrity_check').single.values.first != 'ok' ||
          check.select('PRAGMA foreign_key_check').isNotEmpty) {
        throw StateError('Invalid copy');
      }
    } finally {
      check.close();
    }
    stage.renameSync(path);
  } catch (_) {
    throw StateError('Ledger encryption did not complete');
  }
}
