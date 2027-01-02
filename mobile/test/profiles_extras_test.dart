import 'dart:typed_data';
import 'package:spendwise/core/database/cipher.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/features/transactions/domain/extras.dart';
import 'package:spendwise/features/settings/domain/profiles.dart';
import 'package:spendwise/features/sync/client.dart';
import 'package:spendwise/features/sync/store.dart';
import 'package:spendwise/core/database/database.dart' show AppDatabase;
import 'package:drift/native.dart';
import 'package:spendwise/features/ledger/data/local_ledger.dart';
import 'package:spendwise/features/planning/data/finance_store.dart';
import 'package:spendwise/features/security/backup.dart';
import 'package:timezone/data/latest.dart' as tz;

void main() {
  setUpAll(tz.initializeTimeZones);
  test(
    'profile catalog and secondary keys leave the legacy key accessible',
    () async {
      final original = 'af' * 32;
      FlutterSecureStorage.setMockInitialValues({'database_key_v1': original});
      expect(ledgerVault.aOptions.sharedPreferencesName, 'spendwise_ledger');
      final profiles = const Profiles().named('Second');
      await ledgerVault.write(key: 'ledger_index_v1', value: profiles.encode());
      expect(await ledgerKey(), original);
      final second = await ledgerKey(profiles.names.keys.last);
      expect(second, isNot(original));
      expect(await ledgerKey(profiles.names.keys.last), second);
      expect(await ledgerKey(), original);
    },
  );
  test('unique profile IDs survive rename and preserve the primary key', () {
    final p = const Profiles().named('Work');
    final id = p.names.keys.last;
    final restored = Profiles.decode(
      p.select(id).named('Office', id: id).encode(),
    );
    expect(restored.names[id], 'Office');
    expect(restored.active, id);
    expect(restored.select('').active, '');
    expect(() => p.named(' work '), throwsFormatException);
    expect(
      () =>
          Profiles.decode('{"active":"../","names":{"":"Personal","../":"x"}}'),
      throwsFormatException,
    );
  });
  test('splits reconcile every minor unit after settling a share', () {
    final s = Split(101, ['Ann', 'Ben'], {'Ann'});
    expect([s.share(0), s.share(1), s.share(2)], [34, 34, 33]);
    expect(Split.read(s.toJson()).pending, 33);
    expect(() => Split(100, ['a', 'A'], {}), throwsFormatException);
    expect(() => Split(1, ['Joe'], {}), throwsFormatException);
  });
  test(
    'receipt validation and encrypted backup preserve exact bytes and split',
    () async {
      expect(() => Receipt(Uint8List(12)), throwsFormatException);
      expect(
        () => Receipt(Uint8List(Receipt.maxSize + 1)),
        throwsFormatException,
      );
      final receipt = Receipt(Uint8List.fromList('%PDF-1.4\n%%EOF'.codeUnits));
      expect(receipt.extension, 'pdf');
      final db = AppDatabase(NativeDatabase.memory()),
          copy = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      addTearDown(copy.close);
      expect(SyncClient(SyncStore(db)).sessionKey, SyncClient.key);
      expect(
        SyncClient(SyncStore(copy), profile: 'second').sessionKey,
        isNot(SyncClient.key),
      );
      final b = await LocalLedger(db).watch(null).first;
      final store = FinanceStore(db);
      await store.write(b, 'receipt/demo', null, receipt.toJson());
      await expectLater(
        store.write(b, 'receipt/demo', null, receipt.toJson()),
        throwsFormatException,
      );
      await store.write(b, 'split/demo', null, Split(51, ['A'], {}).toJson());
      expect(await FinanceStore(copy).list(b, 'receipt/demo'), isEmpty);
      final file = await seal(await snapshot(db));
      await restore(copy, await unseal((file.bytes, file.key)));
      expect(
        Receipt.read(
          (await FinanceStore(copy).list(b, 'receipt/demo')).single.data,
        ).bytes,
        receipt.bytes,
      );
      expect(
        Split.read(
          (await FinanceStore(copy).list(b, 'split/demo')).single.data,
        ).pending,
        25,
      );
    },
  );
}
