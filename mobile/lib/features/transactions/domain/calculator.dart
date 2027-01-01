import '../../../core/money.dart';

// Keep fractions exact until the final rounding to the currency's minor unit.
Money calculateAmount(String expression, Currency currency) {
  final input = expression
      .replaceAll('×', '*')
      .replaceAll('÷', '/')
      .replaceAll('−', '-');
  if (input.length > 80 ||
      !RegExp(r'^\d+(?:\.\d+)?(?:[+*/-]\d+(?:\.\d+)?)*$').hasMatch(input)) {
    throw const FormatException('Complete the calculation.');
  }
  var total = BigInt.zero, denominator = BigInt.one;
  var term = BigInt.zero, divisor = BigInt.one;
  for (final part in RegExp(r'([+*/-]?)(\d+)(?:\.(\d+))?').allMatches(input)) {
    final fraction = part[3] ?? '';
    final value = BigInt.parse('${part[2]}$fraction', radix: 10);
    final scale = BigInt.from(10).pow(fraction.length);
    switch (part[1]) {
      case '*':
        term *= value;
        divisor *= scale;
      case '/':
        if (value == BigInt.zero) {
          throw const FormatException('Cannot divide by zero.');
        }
        term *= scale;
        divisor *= value;
      default:
        total = total * divisor + term * denominator;
        denominator *= divisor;
        term = part[1] == '-' ? -value : value;
        divisor = scale;
    }
  }
  total =
      (total * divisor + term * denominator) *
      BigInt.from(10).pow(currency.precision);
  denominator *= divisor;
  final minor = (total + denominator ~/ BigInt.two) ~/ denominator;
  if (minor <= BigInt.zero) {
    throw const FormatException('Enter a positive amount.');
  }
  if (!minor.isValidInt) throw const FormatException('Amount is too large.');
  return Money(minor.toInt(), currency);
}
