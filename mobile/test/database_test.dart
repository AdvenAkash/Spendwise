import 'dart:io';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/core/database/database.dart';
import 'package:spendwise/features/settings/data/local_settings.dart';
import 'package:spendwise/features/settings/domain/settings.dart';

void main() {
  test(
    'fresh file creates one local owner and preserves appearance across restart',
    () async {
      final dir = await Directory.systemTemp.createTemp('spendwise_test');
      addTearDown(() => dir.delete(recursive: true));
      AppDatabase open() => AppDatabase(NativeDatabase(File('${dir.path}/db')));
      final db = open();
      final settings = LocalSettings(db);
      expect(await settings.watch().first, (
        appearance: Appearance.system,
        locale: 'en-IN',
        currency: 'INR',
      ));
      await settings.setAppearance(Appearance.dark);
      await db.close();
      final reopened = open();
      addTearDown(reopened.close);
      expect(
        (await LocalSettings(reopened).watch().first).appearance,
        Appearance.dark,
      );
      expect(await reopened.select(reopened.profiles).get(), hasLength(1));
      expect(
        (await reopened.customSelect('PRAGMA user_version').getSingle())
            .data
            .values
            .single,
        5,
      );
      expect(
        await reopened.customSelect('PRAGMA foreign_key_check').get(),
        isEmpty,
      );
    },
  );
  test(
    'database enforces ownership, currency, transfer and amount constraints',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final owner = (await db.select(db.profiles).getSingle()).id;
      await db.customStatement(
        "INSERT INTO profiles(id,created_at,updated_at) VALUES('other',0,0)",
      );
      for (final (id, user, currency) in [
        ('a', owner, 'INR'),
        ('b', owner, 'INR'),
        ('c', 'other', 'INR'),
        ('d', owner, 'USD'),
      ]) {
        await db.customStatement(
          "INSERT INTO accounts VALUES(?,?,?,'cash',0,?,'wallet',1,0,0,0)",
          [id, user, id, currency],
        );
      }
      Future<void> insert(String to, Object amount) => db.customStatement(
        "INSERT INTO transactions(id,user_id,account_id,destination_account_id,transaction_type,amount_minor,currency,transaction_date,created_at,updated_at) VALUES('tx',?,'a',?,'transfer',?,'INR',0,0,0)",
        [owner, to, amount],
      );
      for (final dest in ['a', 'c', 'd', 'missing']) {
        await expectLater(insert(dest, 100), throwsA(isA<SqliteException>()));
      }
      for (final amount in [0, -1, '1.2']) {
        await expectLater(insert('b', amount), throwsA(isA<SqliteException>()));
      }
      await insert('b', 19950);
      expect((await db.select(db.transactions).getSingle()).amountMinor, 19950);
    },
  );
}
