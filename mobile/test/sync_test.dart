import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/core/database/database.dart';
import 'package:spendwise/features/sync/client.dart';
import 'package:spendwise/features/sync/store.dart';
import 'package:uuid/uuid.dart';

SyncStore device() {
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  return SyncStore(db);
}

Future<void> seed(AppDatabase db) async {
  final owner = (await db.select(db.profiles).getSingle()).id;
  final cat = (await db.select(db.categories).get())
      .firstWhere((c) => c.transactionType == 'expense')
      .id;
  final account = const Uuid().v4(), tx = const Uuid().v4();
  await db.customStatement(
    "INSERT INTO accounts VALUES(?,?,'Wallet','cash',0,'INR','cash',123,0,1,1)",
    [account, owner],
  );
  await db.customStatement(
    """INSERT INTO transactions(id,user_id,account_id,category_id,transaction_type,amount_minor,currency,transaction_date,created_at,updated_at)
 VALUES(?,?,?,?,'expense',9007199254740993,'INR',123456789,1,1)""",
    [tx, owner, account, cat],
  );
  await db.customStatement("INSERT INTO entry_tags VALUES(?,'trip')", [tx]);
  await db.customStatement(
    "INSERT INTO budgets VALUES(?,?,?,'expense',1500,'INR','2026-01-01','2026-02-01',1,1,'50,90')",
    [const Uuid().v4(), owner, cat],
  );
  await db.customStatement(
    "INSERT INTO recurring_rules VALUES(?,?,?,?,'INR','expense',120,'monthly','2026-01-01','2026-01-01',NULL,1,1,1,1)",
    [const Uuid().v4(), owner, account, cat],
  );
}

void main() {
  test('retry payload survives database close and reopen', () async {
    final dir = await Directory.systemTemp.createTemp('spendwise-retry');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/db.sqlite');
    final first = SyncStore(AppDatabase(NativeDatabase(file)));
    await first.bind('cloud');
    final payload = await first.batch();
    await first.db.close();
    final second = SyncStore(AppDatabase(NativeDatabase(file)));
    addTearDown(second.db.close);
    expect(await second.batch(retries: true), payload);
  });
  test(
    'opt-in, rollback, retry identity and newer changes survive an old acknowledgement',
    () async {
      final s = device();
      await seed(s.db);
      expect(await s.pending(), 0);
      await s.bind('owner');
      await expectLater(s.bind('someone else'), throwsFormatException);
      final items = await s.batch();
      await expectLater(
        s.db.transaction(() async {
          await s.db.customStatement('UPDATE transactions SET amount_minor=1');
          throw StateError('rollback');
        }),
        throwsStateError,
      );
      await s.db.customStatement('UPDATE accounts SET opening_balance_minor=9');
      expect(
        jsonEncode(await SyncStore(s.db).batch(retries: true)),
        jsonEncode(items),
      );
      await s.acknowledge(items, [
        for (final i in items)
          {
            'operation_id': i['wire']['operation_id'],
            'status': 'applied',
            'version': 1,
          },
      ]);
      final next = (await s.batch()).single['wire'];
      expect(next['base_version'], 1);
      expect(next['data']['opening_balance_minor'], 9);
      expect(
        (await s.db.select(s.db.transactions).getSingle()).amountMinor,
        9007199254740993,
      );
    },
  );
  test(
    'a bad page rolls back its cursor, suppression flag and previously applied entries',
    () async {
      final s = device();
      await s.bind('a');
      await expectLater(
        s.receive({
          'changes': [
            {
              'entity_type': 'accounts',
              'entity_id': 'abc',
              'entity_version': 1,
              'payload': {
                'name': 'Cash',
                'account_type': 'cash',
                'currency': 'INR',
                'opening_balance_minor': 0,
                'icon': 'other',
                'color': 1,
                'is_archived': false,
                'created_at': '2026-01-01',
                'updated_at': '2026-01-01',
              },
            },
            {'entity_type': 'bad'},
          ],
          'next_cursor': 2,
        }),
        throwsStateError,
      );
      expect((await s.state())!['cursor'], 0);
      expect((await s.state())!['applying'], 0);
      expect(await s.db.select(s.db.accounts).get(), isEmpty);
    },
  );
  test(
    'network failure leaves a retryable request and local entries intact',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final store = device();
      await seed(store.db);
      final client = SyncClient(store);
      final owner = '$endpoint/test';
      await store.bind(owner);
      await client.vault.write(
        key: SyncClient.key,
        value: jsonEncode({
          'owner': owner,
          'server': endpoint,
          'access_token': 'test-only',
        }),
      );
      await client.resume();
      final frozen = await store.batch();
      client.http.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            handler.reject(
              DioException(
                requestOptions: options,
                type: DioExceptionType.connectionError,
              ),
            );
          },
        ),
      );
      await expectLater(client.sync(), throwsA(isA<DioException>()));
      expect(await store.batch(retries: true), frozen);
      expect((await store.state())!['cursor'], 0);
      expect(
        (await store.db.select(store.db.transactions).getSingle()).amountMinor,
        9007199254740993,
      );
      client.http.close();
    },
  );
  if (!const bool.fromEnvironment('SYNC_TEST')) return;
  test('loopback API with two independent ledgers', () async {
    expect(Uri.parse(endpoint).host, '127.0.0.1');
    FlutterSecureStorage.setMockInitialValues({});
    final a = device(), b = device();
    final one = SyncClient(a), two = SyncClient(b);
    final email = '${const Uuid().v4()}@example.com',
        password = const Uuid().v4();
    await seed(a.db);
    await one.connect(email, password, 'Tester');
    final Json session = jsonDecode(
      (await one.vault.read(key: SyncClient.key))!,
    );
    addTearDown(() async {
      await one.http.delete(
        'users/me',
        options: Options(
          headers: {'Authorization': "Bearer ${session['access_token']}"},
        ),
      );
    });
    await one.sync();
    expect(await a.issues(), isEmpty);
    await two.connect(email, password, null);
    final Json stale = jsonDecode((await two.vault.read(key: SyncClient.key))!);
    stale['access_token'] = 'expired';
    await two.vault.write(key: SyncClient.key, value: jsonEncode(stale));
    await two.resume();
    await two.sync();
    expect(await b.pending(), 0);
    expect(await b.db.select(b.db.categories).get(), hasLength(31));
    expect(
      (await b.db.select(b.db.transactions).getSingle()).amountMinor,
      9007199254740993,
    );
    expect((await b.db.select(b.db.entryTags).getSingle()).tag, 'trip');
    expect((await b.db.select(b.db.budgets).getSingle()).thresholds, '50,90');
    expect((await b.db.select(b.db.recurringRules).getSingle()).reminder, true);
    await a.db.customStatement("UPDATE transactions SET amount_minor=34");
    await b.db.customStatement("UPDATE transactions SET amount_minor=45");
    await one.sync();
    await two.sync();
    expect((await b.db.select(b.db.transactions).getSingle()).amountMinor, 45);
    await b.resolve((await b.issues()).single, cloud: false);
    await two.sync();
    await one.sync();
    expect((await a.db.select(a.db.transactions).getSingle()).amountMinor, 45);
    await b.db.customStatement('UPDATE transactions SET amount_minor=78');
    await a.db.customStatement('UPDATE transactions SET deleted_at=9');
    await one.sync();
    await two.sync();
    await b.resolve((await b.issues()).single, cloud: true);
    expect(
      (await b.db.select(b.db.transactions).getSingle()).deletedAt,
      isNotNull,
    );
    await two.disconnect();
  });
}
