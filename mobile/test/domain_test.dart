import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/core/money.dart';
import 'package:spendwise/features/transactions/domain/ledger_entry.dart';

void main() {
  test('minor units respect currency precision and signed 64-bit limits', () {
    expect(Money.parse('199.50', Currency.inr).minor, 19950);
    expect(Money.parse('-0.1', Currency.kwd).minor, -100);
    expect(() => Money.parse('1.0', Currency.jpy), throwsFormatException);
    for (final value in ['1.001', '1e2', 'NaN', '92233720368547758.08']) {
      expect(() => Money.parse(value, Currency.inr), throwsFormatException);
    }
    final max = Money.parse('92233720368547758.07', Currency.inr);
    expect(() => max + const Money(1, Currency.inr), throwsRangeError);
    expect(() => max + const Money(1, Currency.usd), throwsArgumentError);
  });
  test('transfers require two accounts, positive amount and UTC instant', () {
    LedgerEntry transfer(String? to, int amount) => LedgerEntry(
      id: 'id',
      accountId: 'a',
      destinationId: to,
      amount: Money(amount, Currency.inr),
      kind: EntryKind.transfer,
      occurredAt: DateTime(2024, 2, 29),
    );
    expect(() => transfer('a', 20), throwsArgumentError);
    expect(() => transfer(null, 20), throwsArgumentError);
    expect(() => transfer('b', 0), throwsArgumentError);
    expect(transfer('b', 1).occurredAt.isUtc, isTrue);
  });
}
