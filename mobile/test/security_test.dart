import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/core/database/cipher.dart';
import 'package:spendwise/core/database/database.dart';
import 'package:spendwise/features/security/backup.dart';

void main() {
  for (final version in [5, 6, 7]) {
    test(
      'restore a v$version encrypted backup with empty planning tables',
      () async {
        final source = AppDatabase(NativeDatabase.memory());
        final target = AppDatabase(NativeDatabase.memory());
        addTearDown(source.close);
        addTearDown(target.close);
        final original = await snapshot(source);
        final legacy = {...original}..remove('finance_items');
        if (version < 7) {
          legacy
            ..remove('savings_goals')
            ..remove('rule_details');
        }
        if (version == 5) {
          legacy
            ..remove('entry_templates')
            ..remove('favourite_categories');
        }
        final cipher = AesGcm.with256bits();
        final key = await cipher.newSecretKey();
        final header = utf8.encode('SPENDWISE-1:');
        final box = await cipher.encrypt(
          utf8.encode(jsonEncode({'schema': version, 'data': legacy})),
          secretKey: key,
          aad: header,
        );
        final decoded = await unseal((
          Uint8List.fromList([...header, ...box.concatenation()]),
          base64Url.encode(await key.extractBytes()),
        ));
        await restore(target, decoded);
        expect(await snapshot(target), original);
      },
    );
  }
  test(
    'resume interrupted initialization without duplicating the owner',
    () async {
      final dir = await Directory.systemTemp.createTemp('spendwise-resume');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/ledger.sqlite');
      final db = AppDatabase(NativeDatabase(file));
      final owner = (await db.select(db.profiles).getSingle()).id;
      final count = (await db.select(db.categories).get()).length;
      await db.customStatement('DROP INDEX tag_lookup');
      await db.customStatement('PRAGMA user_version=0');
      await db.close();
      final resumed = AppDatabase(NativeDatabase(file));
      addTearDown(resumed.close);
      expect((await resumed.select(resumed.profiles).getSingle()).id, owner);
      expect((await resumed.select(resumed.categories).get()).length, count);
      expect(
        await resumed
            .customSelect(
              "SELECT name FROM sqlite_master WHERE name='tag_lookup'",
            )
            .get(),
        hasLength(1),
      );
    },
  );
  test(
    'fresh encrypted database starts on a Drift worker and reopens',
    () async {
      final dir = await Directory.systemTemp.createTemp('spendwise-fresh');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/ledger.sqlite');
      final key = 'af' * 32;
      AppDatabase open() => AppDatabase(
        NativeDatabase.createInBackground(
          file,
          setup: (raw) => unlockLedger(raw, key),
        ),
      );
      final db = open();
      final owner = (await db.select(db.profiles).getSingle()).id;
      await db.close();
      final reopened = open();
      expect((await reopened.select(reopened.profiles).getSingle()).id, owner);
      await reopened.close();
    },
  );
  test(
    'migrate existing ledger, reopen with key and reject wrong keys',
    () async {
      final dir = await Directory.systemTemp.createTemp('spendwise-security');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/test.sqlite');
      final db = AppDatabase(NativeDatabase(file));
      final owner = (await db.select(db.profiles).getSingle()).id;
      await db.close();
      final key = 'ab' * 32;
      migrateLedger(file.path, key);
      migrateLedger(file.path, key);
      expect(
        String.fromCharCodes(await file.readAsBytes()),
        isNot(contains(owner)),
      );
      final wrong = sqlite3.open(file.path);
      expect(() => unlockLedger(wrong, 'cd' * 32), throwsStateError);
      wrong.close();
      final reopened = AppDatabase(
        NativeDatabase(file, setup: (raw) => unlockLedger(raw, key)),
      );
      expect((await reopened.select(reopened.profiles).getSingle()).id, owner);
      await reopened.close();
    },
  );
  test(
    'encrypted round trip, rollback, duplicates, tamper and wrong key',
    () async {
      final db = AppDatabase(NativeDatabase.memory()),
          other = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      addTearDown(other.close);
      final owner = (await db.select(db.profiles).getSingle()).id;
      for (final id in ['a', 'b']) {
        await db.customStatement(
          "INSERT INTO accounts VALUES(?,?,?,'cash',12345,'INR','cash',123,0,1,1)",
          [id, owner, id],
        );
      }
      await db.customStatement(
        "INSERT INTO transactions(id,user_id,account_id,destination_account_id,transaction_type,amount_minor,currency,transaction_date,created_at,updated_at) VALUES('t',?,'a','b','transfer',101,'INR',1,1,1)",
        [owner],
      );
      final original = await snapshot(db);
      final encrypted = await seal(original);
      final decoded = await unseal((encrypted.bytes, encrypted.key));
      final initial = await snapshot(other);
      await expectLater(
        restore(other, {
          ...decoded,
          'transactions': [
            ...decoded['transactions']!,
            ...decoded['transactions']!,
          ],
        }),
        throwsA(anything),
      );
      expect(await snapshot(other), initial);
      await restore(other, decoded);
      expect(await snapshot(other), original);
      await expectLater(restore(other, decoded), throwsFormatException);
      await expectLater(
        unseal((encrypted.bytes, (await seal(original)).key)),
        throwsFormatException,
      );
      encrypted.bytes.last ^= 1;
      await expectLater(
        unseal((encrypted.bytes, encrypted.key)),
        throwsFormatException,
      );
    },
  );
}
