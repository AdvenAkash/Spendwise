import '../../ledger/domain/book.dart';

String isoDay(DateTime d) =>
    DateTime.utc(d.year, d.month, d.day).toIso8601String().substring(0, 10);
DateTime calendar(String s) => DateTime.parse('${s}T00:00:00Z');
DateTime today(Book b) => calendar(isoDay(b.local(DateTime.now())));

enum BudgetStatus { normal, warning, exceeded }

Set<int> parseThresholds(String input) {
  if (input.trim().isEmpty) return {};
  final values = <int>{};
  for (final part in input.split(',')) {
    final n = int.tryParse(part.trim(), radix: 10);
    if (n == null || n < 1 || n > 100) {
      throw const FormatException(
        'Use percentages between 1 and 100, separated by commas.',
      );
    }
    values.add(n);
  }
  return values;
}

class PlanBudget {
  PlanBudget(this.id, this.category, this.limit, this.spent, this.thresholds);
  final String id;
  final String? category;
  final int limit;
  final BigInt spent;
  final Set<int> thresholds;
  BigInt get remaining => BigInt.from(limit) - spent;
  BigInt get percent => spent * BigInt.from(100) ~/ BigInt.from(limit);
  BudgetStatus get status => percent >= BigInt.from(100)
      ? BudgetStatus.exceeded
      : percent >= BigInt.from(80)
      ? BudgetStatus.warning
      : BudgetStatus.normal;
  Iterable<int> get reached =>
      thresholds.where((n) => percent >= BigInt.from(n));
}

enum Frequency { daily, weekly, monthly, quarterly, yearly }

DateTime advance(DateTime due, int anchor, Frequency frequency) {
  if (frequency == Frequency.daily || frequency == Frequency.weekly) {
    return DateTime.utc(
      due.year,
      due.month,
      due.day + (frequency == Frequency.daily ? 1 : 7),
    );
  }
  final next =
      due.month +
      (frequency == Frequency.monthly
          ? 1
          : frequency == Frequency.quarterly
          ? 3
          : 12);
  final last = DateTime.utc(due.year, next + 1, 0).day;
  return DateTime.utc(due.year, next, anchor > last ? last : anchor);
}

class Rule {
  const Rule({
    required this.id,
    required this.account,
    required this.category,
    required this.kind,
    required this.amount,
    required this.frequency,
    required this.start,
    required this.due,
    this.end,
    this.active = true,
    this.reminder = false,
  });
  final String id, account, category;
  final EntryKind kind;
  final int amount;
  final Frequency frequency;
  final DateTime start, due;
  final DateTime? end;
  final bool active, reminder;
  bool get finished => end != null && due.isAfter(end!);
  DateTime get next => advance(due, start.day, frequency);
}

abstract interface class Plans {
  Stream<List<PlanBudget>> budgets(Book b);
  Stream<List<Rule>> rules(Book b);
  Future<void> budget(
    Book b,
    String? category,
    int amount,
    Set<int> thresholds, {
    String? id,
  });
  Future<void> saveRule(Book b, Rule value);
  Future<void> pause(Rule rule, bool paused);
  Future<void> confirm(Book b, Rule rule);
  Future<void> notify(PlanBudget budget, Future<void> Function(int) send);
}
