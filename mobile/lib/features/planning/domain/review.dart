import '../../analytics/domain/report.dart';
import 'plans.dart';

class SpendingPace {
  SpendingPace(DateTime day, PlanBudget budget, BigInt spentToDate)
    : days = DateTime.utc(day.year, day.month + 1, 0).day - day.day + 1,
      remaining = budget.remaining,
      forecast =
          (spentToDate *
                  BigInt.from(DateTime.utc(day.year, day.month + 1, 0).day) +
              BigInt.from(day.day ~/ 2)) ~/
          BigInt.from(day.day);
  final int days;
  final BigInt remaining, forecast;
  BigInt get allowance =>
      remaining.isNegative ? BigInt.zero : remaining ~/ BigInt.from(days);
}

extension Review on Report {
  int completedNoSpendDays(DateTime today) => buckets
      .where((d) => d.start.isBefore(today) && d.expenses == BigInt.zero)
      .length;
  String? get biggestRise {
    String? id;
    var delta = BigInt.zero;
    for (final key in current.keys) {
      if (difference(key) > delta) {
        id = key;
        delta = difference(key);
      }
    }
    return id;
  }
}

// Count outstanding charges in a half-open civil date range, including the
// final occurrence on the rule's end day. Skip old arrears in constant time.
BigInt subscriptionCost(Iterable<Rule> rules, DateTime from, DateTime until) {
  var total = BigInt.zero;
  for (final r in rules) {
    if (!r.bill || !r.subscription) continue;
    final stop = r.end != null && r.end!.isBefore(until)
        ? shift(r.end!, 1)
        : until;
    if (!from.isBefore(stop) || !r.due.isBefore(stop)) continue;
    final step = switch (r.frequency) {
      Frequency.daily => 1,
      Frequency.weekly => 7,
      _ => 0,
    };
    if (step > 0) {
      int before(DateTime d) => d.isAfter(r.due)
          ? (d.difference(r.due).inDays + step - 1) ~/ step
          : 0;
      total += BigInt.from(r.amount) * BigInt.from(before(stop) - before(from));
    } else {
      var due = r.due;
      if (due.isBefore(from)) {
        final months = switch (r.frequency) {
          Frequency.monthly => 1,
          Frequency.quarterly => 3,
          _ => 12,
        };
        final gap = (from.year - due.year) * 12 + from.month - due.month;
        final jumps = gap ~/ months;
        if (jumps > 0) {
          final previous = DateTime.utc(
            due.year,
            due.month + (jumps - 1) * months,
          );
          due = advance(previous, r.start.day, r.frequency);
        }
      }
      while (due.isBefore(stop)) {
        if (!due.isBefore(from)) total += BigInt.from(r.amount);
        due = advance(due, r.start.day, r.frequency);
      }
    }
  }
  return total;
}
