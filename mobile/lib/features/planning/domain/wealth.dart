import 'debt.dart';
import 'plans.dart';

class Holding {
  Holding(this.name, this.cost, this.value, this.asOf) {
    if (name.trim().isEmpty || name.length > 50 || cost < 0 || value < 0) {
      throw const FormatException('Enter a name and non-negative amounts.');
    }
  }
  final String name;
  final int cost, value;
  final DateTime asOf;
  factory Holding.read(Map<String, dynamic> m) =>
      Holding(m['name'], m['cost'], m['value'], calendar(m['asOf']));
  Map<String, dynamic> toJson() => {
    'name': name,
    'cost': cost,
    'value': value,
    'asOf': isoDay(asOf),
  };
}

class Wealth {
  Wealth(
    Iterable<BigInt> balances,
    Iterable<Debt> debts,
    Iterable<Holding> holdings,
  ) {
    for (final n in balances) {
      if (n.isNegative) {
        liabilities -= n;
      } else {
        assets += n;
      }
    }
    for (final d in debts) {
      if (d.type == DebtType.lent) {
        assets += BigInt.from(d.balance);
      } else {
        liabilities += BigInt.from(d.balance);
      }
    }
    for (final h in holdings) {
      assets += BigInt.from(h.value);
    }
  }
  BigInt assets = BigInt.zero, liabilities = BigInt.zero;
  BigInt get net => assets - liabilities;
}

class CardCycle {
  CardCycle(this.account, this.closing, this.grace, this.remind) {
    if (account.isEmpty ||
        closing < 1 ||
        closing > 31 ||
        grace < 1 ||
        grace > 28) {
      throw const FormatException(
        'Use a closing day of 1–31 and 1–28 days to pay.',
      );
    }
  }
  final String account;
  final int closing, grace;
  final bool remind;
  factory CardCycle.read(Map<String, dynamic> m) =>
      CardCycle(m['account'], m['closing'], m['grace'], m['remind']);
  Map<String, dynamic> toJson() => {
    'account': account,
    'closing': closing,
    'grace': grace,
    'remind': remind,
  };
  DateTime nextClose(DateTime day) {
    final current = advance(
      DateTime.utc(day.year, day.month - 1),
      closing,
      Frequency.monthly,
    );
    return current.isBefore(day)
        ? advance(current, closing, Frequency.monthly)
        : current;
  }

  DateTime nextDue(DateTime day) =>
      nextClose(day.subtract(Duration(days: grace))).add(Duration(days: grace));
}
