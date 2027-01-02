import 'dart:io';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:spendwise/core/database/cipher.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/core/database/database.dart';
import 'package:spendwise/features/ledger/data/local_ledger.dart';
import 'package:spendwise/features/ledger/domain/book.dart';
import 'package:spendwise/features/security/backup.dart';
import 'package:timezone/data/latest.dart' as tz;
import '../test_driver/large_ledger.dart' show seedLargeLedger;

void main() {
  setUpAll(tz.initializeTimeZones);
  test(
    'missing key does not overwrite a protected ledger or mint a replacement',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final dir = await Directory.systemTemp.createTemp('protected-ledger');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/test.sqlite');
      await file.writeAsBytes(List.filled(32, 97));
      await expectLater(ledgerKey('secondary', file), throwsStateError);
      expect(await ledgerVault.read(key: 'database_key_v1_secondary'), isNull);
      expect(await file.length(), 32);
    },
  );
  test(
    'preview rejects extra profiles and malformed reminders before changing the target',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final initial = await snapshot(db);
      for (final invalid in [
        {
          ...initial,
          'profiles': [
            ...initial['profiles']!,
            {...initial['profiles']!.single, 'id': 'foreign'},
          ],
        },
        {
          ...initial,
          'expense_reminders': <Map<String, dynamic>>[
            {'singleton': 1, 'enabled': 1, 'minutes': '9999'},
          ],
        },
      ]) {
        await expectLater(restore(db, invalid), throwsFormatException);
        expect(await snapshot(db), initial);
      }
    },
  );
  test(
    'encrypted profile files remain isolated after restore and reopen',
    () async {
      final dir = await Directory.systemTemp.createTemp('isolated-ledgers');
      addTearDown(() => dir.delete(recursive: true));
      AppDatabase open(String id, String key) => AppDatabase(
        NativeDatabase(
          File('${dir.path}/$id.sqlite'),
          setup: (db) => unlockLedger(db, key),
        ),
      );
      final personal = open('personal', 'ab' * 32);
      final second = open('second', 'cd' * 32);
      final source = await snapshot(personal);
      final file = await seal(source);
      final invalid = await seal({
        ...source,
        'profiles': <Map<String, dynamic>>[
          {...source['profiles']!.single, 'timezone': 'not-a-zone'},
        ],
      });
      await expectLater(
        compute(previewBackup, (invalid.bytes, invalid.key)),
        throwsA(anything),
      );
      final preview = await compute(previewBackup, (file.bytes, file.key));
      await restore(second, preview);
      await LocalLedger(second).hide(true);
      await personal.close();
      await second.close();
      final a = open('personal', 'ab' * 32), b = open('second', 'cd' * 32);
      addTearDown(a.close);
      addTearDown(b.close);
      expect((await LocalLedger(a).watch(null).first).hidden, isFalse);
      expect((await LocalLedger(b).watch(null).first).hidden, isTrue);
    },
  );

  test(
    '10k ledger restores into a separate profile with exact totals and history',
    () async {
      final source = AppDatabase(NativeDatabase.memory());
      final target = AppDatabase(NativeDatabase.memory());
      addTearDown(source.close);
      addTearDown(target.close);
      await seedLargeLedger(source);
      final ledger = LocalLedger(source);
      final current = await ledger.watch(null).first;
      final full = await ledger.watch(null, includePostings: true).first;
      expect(current.recentAccount, full.recentAccount);
      expect(current.recentCategories, full.recentCategories);
      expect(current.total, full.total);
      final clock = Stopwatch()..start();
      for (var i = 0; i < 5; i++) {
        final b = await ledger.watch(null).first;
        expect(b.total, current.total);
        expect(b.recentAccount, 'Wallet');
        final rows = await ledger.history(const HistoryQuery(limit: 40)).first;
        expect(rows.length, 40);
        expect(rows.first.id, 'qa-1');
      }
      final reads = clock.elapsedMilliseconds;
      final archive = await seal(await snapshot(source));
      final decoded = await unseal((archive.bytes, archive.key));
      clock.reset();
      await restore(target, decoded);
      final elapsed = clock.elapsedMilliseconds;
      final restored = await LocalLedger(target).watch(null).first;
      expect(restored.total, BigInt.from(20000000 - 50005000));
      expect(restored.total, current.total);
      expect(restored.expense, current.expense);
      expect(restored.recentAccount, current.recentAccount);
      expect(restored.recentCategories, current.recentCategories);
      await expectLater(restore(target, decoded), throwsFormatException);
      expect((await ledger.watch(null).first).total, current.total);
      // Informational timings, independent of host speed.
      // ignore: avoid_print
      print(
        '10k ledger: five summary/history pairs ${reads}ms, restore ${elapsed}ms',
      );
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
