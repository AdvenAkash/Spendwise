enum Currency {
  inr('INR', 2),
  usd('USD', 2),
  eur('EUR', 2),
  jpy('JPY', 0),
  kwd('KWD', 3);

  const Currency(this.code, this.precision);
  final String code;
  final int precision;
}

final class Money {
  const Money(this.minor, this.currency);
  final int minor;
  final Currency currency;

  factory Money.parse(String input, Currency currency) {
    final match = RegExp(r'^(-?)([0-9]+)(?:\.([0-9]+))?$').firstMatch(input);
    if (match == null || input.length > 24) {
      throw const FormatException('Invalid amount');
    }
    final fraction = match[3] ?? '';
    if (fraction.length > currency.precision) {
      throw const FormatException('Invalid precision');
    }
    final digits =
        '${match[1]}${match[2]}${fraction.padRight(currency.precision, '0')}';
    return Money(int.parse(digits, radix: 10), currency);
  }

  Money operator +(Money other) {
    if (currency != other.currency) {
      throw ArgumentError('Currencies must match');
    }
    final sum = BigInt.from(minor) + BigInt.from(other.minor);
    if (!sum.isValidInt) throw RangeError('Amount exceeds storage range');
    return Money(sum.toInt(), currency);
  }
}
