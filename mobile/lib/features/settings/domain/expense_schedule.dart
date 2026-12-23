import 'package:timezone/timezone.dart' as tz;

class ExpenseSchedule {
  ExpenseSchedule(this.enabled, Iterable<int> times)
    : minutes = List.unmodifiable(times.toList()..sort()) {
    if (minutes.isEmpty ||
        minutes.length > 3 ||
        minutes.any((value) => value < 0 || value >= 1440)) {
      throw const FormatException('Choose one to three daily times.');
    }
    if (minutes.toSet().length != minutes.length) {
      throw const FormatException('Choose a different time for each reminder.');
    }
  }

  final bool enabled;
  final List<int> minutes;

  static final defaults = ExpenseSchedule(false, [13 * 60, 20 * 60]);

  static tz.TZDateTime next(tz.TZDateTime now, int minute) {
    tz.TZDateTime at(int day) => tz.TZDateTime(
      now.location,
      now.year,
      now.month,
      day,
      minute ~/ 60,
      minute % 60,
    );
    final today = at(now.day);
    return today.isAfter(now) ? today : at(now.day + 1);
  }
}
