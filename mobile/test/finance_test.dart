import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/features/planning/domain/wealth.dart';
import 'package:spendwise/features/planning/domain/debt.dart';
import 'package:spendwise/features/planning/data/finance_store.dart';
import 'package:spendwise/features/ledger/data/local_ledger.dart';
import 'package:spendwise/features/security/backup.dart';
import 'package:spendwise/core/database/database.dart';
import 'package:drift/native.dart';
import 'package:timezone/data/latest.dart' as tz;

void main() {
  setUpAll(tz.initializeTimeZones);
  test('credit cycle handles February and cross-month payment windows', () {
    final c = CardCycle('card', 31, 15, true);
    expect(c.nextClose(DateTime.utc(2024, 2, 15)), DateTime.utc(2024, 2, 29));
    expect(c.nextDue(DateTime.utc(2024, 2, 15)), DateTime.utc(2024, 2, 15));
    expect(c.nextDue(DateTime.utc(2024, 2, 16)), DateTime.utc(2024, 3, 15));
    expect(() => CardCycle('card', 0, 0, false), throwsFormatException);
  });
  test(
    'net worth treats card debt once and separates loans from receivables',
    () {
      final w = Wealth(
        [BigInt.from(1000), BigInt.from(-200)],
        [
          Debt('Sam', DebtType.lent, 100, 0, null),
          Debt('Alex', DebtType.borrowed, 350, 0, null),
        ],
        [Holding('Fund', 400, 500, DateTime.utc(2026))],
      );
      expect(w.assets, BigInt.from(1600));
      expect(w.liabilities, BigInt.from(550));
      expect(w.net, BigInt.from(1050));
    },
  );
  final jan = DateTime.utc(2024, 1, 31);
  final loan = Debt('Bank', DebtType.loan, 1000, 550, jan);
  final payment = (total: 550, interest: 50, day: jan);
  test('EMI excludes interest and retains calendar anchor', () {
    final next = loan.withPayments([payment]);
    expect(next.due, DateTime.utc(2024, 2, 29));
    expect(next.balance, 500);
    expect(next.interest, BigInt.from(50));
    expect(loan.withPayments([payment, payment]).due, isNull);
    expect(
      () => loan.withPayments([payment, payment, payment]),
      throwsFormatException,
    );
    expect(
      () => loan.withPayments([(total: 1, interest: 2, day: jan)]),
      throwsFormatException,
    );
  });
  test(
    'private finance records survive backup and reject stale edits',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final store = FinanceStore(db);
      final b = await LocalLedger(db).watch(null).first;
      await store.write(b, 'debt', null, loan.toJson());
      final item = (await store.list(b, 'debt')).single;
      await store.write(b, 'debt', item, loan.withPayments([payment]).toJson());
      await expectLater(
        store.write(b, 'debt', item, null),
        throwsFormatException,
      );
      final file = await seal(await snapshot(db));
      final copy = AppDatabase(NativeDatabase.memory());
      addTearDown(copy.close);
      await restore(copy, await unseal((file.bytes, file.key)));
      expect(
        Debt.read(
          (await FinanceStore(copy).list(b, 'debt')).single.data,
        ).balance,
        500,
      );
      expect((await LocalLedger(db).watch(null).first).total, BigInt.zero);
    },
  );
}
