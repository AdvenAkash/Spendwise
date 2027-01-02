import 'plans.dart';

enum DebtType {
  loan('Loan / EMI'),
  borrowed('Borrowed'),
  lent('Lent');

  const DebtType(this.label);
  final String label;
}

typedef Payment = ({int total, int interest, DateTime day});

class Debt {
  Debt(
    this.name,
    this.type,
    this.principal,
    this.emi,
    this.first, [
    this.payments = const [],
  ]) {
    if (name.trim().isEmpty ||
        name.length > 50 ||
        principal <= 0 ||
        emi < 0 ||
        type == DebtType.loan && (emi == 0 || first == null)) {
      throw const FormatException(
        'Enter a name and positive principal. Loans need an EMI and first due date.',
      );
    }
    if (payments.any(
          (p) => p.total <= 0 || p.interest < 0 || p.interest > p.total,
        ) ||
        remaining.isNegative) {
      throw const FormatException('Check interest and remaining principal.');
    }
  }
  final String name;
  final DebtType type;
  final int principal, emi;
  final DateTime? first;
  final List<Payment> payments;
  late final BigInt remaining = payments.fold(
    BigInt.from(principal),
    (n, p) => n - BigInt.from(p.total - p.interest),
  );
  int get balance => remaining.toInt();
  BigInt get interest =>
      payments.fold(BigInt.zero, (n, p) => n + BigInt.from(p.interest));
  DateTime? get due {
    final start = first;
    if (start == null || balance == 0) return null;
    if (type != DebtType.loan || payments.isEmpty) return start;
    return advance(
      DateTime.utc(start.year, start.month + payments.length - 1),
      start.day,
      Frequency.monthly,
    );
  }

  Debt withPayments(List<Payment> values) =>
      Debt(name, type, principal, emi, first, values);
  Map<String, dynamic> toJson() => {
    'name': name,
    'type': type.name,
    'principal': principal,
    'emi': emi,
    'first': first == null ? null : isoDay(first!),
    'payments': [
      for (final p in payments) [p.total, p.interest, isoDay(p.day)],
    ],
  };
  factory Debt.read(Map<String, dynamic> map) => Debt(
    map['name'],
    DebtType.values.byName(map['type']),
    map['principal'],
    map['emi'],
    map['first'] == null ? null : calendar(map['first']),
    [
      for (final p in map['payments'] as List)
        (total: p[0] as int, interest: p[1] as int, day: calendar(p[2])),
    ],
  );
}
