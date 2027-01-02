import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;
import '../domain/plans.dart';
import '../domain/wealth.dart';
import '../../settings/domain/expense_schedule.dart';
import '../../ledger/domain/book.dart';

class Alerts {
  final plugin = FlutterLocalNotificationsPlugin();
  late final initialized = plugin.initialize(
    const InitializationSettings(
      android: AndroidInitializationSettings('ic_notice'),
    ),
  );
  static const details = NotificationDetails(
    android: AndroidNotificationDetails(
      'planning',
      'Budget and payment reminders',
      importance: Importance.defaultImportance,
      visibility: NotificationVisibility.private,
    ),
  );
  int key(String s) =>
      s.codeUnits.fold<int>(7, (v, n) => (31 * v + n) & 0x7fffffff);
  Future<void> allow() async {
    await initialized;
    final android = plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (await android?.requestNotificationsPermission() != true) {
      throw const FormatException(
        'Allow notifications in Android settings or turn alerts off.',
      );
    }
  }

  Future<void> threshold(String id, int n) async {
    await initialized;
    await plugin.show(
      key('$id-$n'),
      'Budget update',
      'A monthly budget reached $n%. Open Spendwise to review.',
      details,
    );
  }

  final _scheduled = <String, int>{};

  Future<void> expenseReminders(ExpenseSchedule plan, tz.Location zone) async {
    await initialized;
    const expenseDetails = NotificationDetails(
      android: AndroidNotificationDetails(
        'expense_check_in',
        'Daily expense reminders',
        visibility: NotificationVisibility.private,
      ),
    );
    final now = tz.TZDateTime.now(zone);
    for (var slot = 0; slot < 3; slot++) {
      // Budget and recurring alert IDs are nonnegative.
      final id = -100 - slot;
      if (!plan.enabled || slot >= plan.minutes.length) {
        await plugin.cancel(id);
        continue;
      }
      await plugin.zonedSchedule(
        id,
        'Time to log your expenses',
        'Spent anything today? Tap to add it in Spendwise.',
        ExpenseSchedule.next(now, plan.minutes[slot]),
        expenseDetails,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.time,
      );
    }
  }

  Future<void> card(Book b, CardCycle cycle) async {
    await initialized;
    final slot = 'card-${cycle.account}';
    final id = key(slot);
    final now = tz.TZDateTime.now(b.zone);
    final day = calendar(isoDay(now));
    final due = cycle.nextDue(
      now.hour >= 9 ? day.add(const Duration(days: 1)) : day,
    );
    final time = b.date(due.year, due.month, due.day, 9);
    if (!cycle.remind) {
      await plugin.cancel(id);
      _scheduled.remove(slot);
      return;
    }
    if (_scheduled[slot] == time.millisecondsSinceEpoch) return;
    await plugin.zonedSchedule(
      id,
      'Credit card reminder',
      'Check your statement and payment status.',
      time,
      details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
    _scheduled[slot] = time.millisecondsSinceEpoch;
  }

  Future<void> schedule(Book b, Rule r) async {
    await initialized;
    final id = key(r.id);
    final day = r.reminderDate(b);
    final due = b.date(day.year, day.month, day.day, 9);
    final enabled =
        r.active &&
        r.reminder &&
        !r.finished &&
        due.isAfter(tz.TZDateTime.now(b.zone));
    final stamp = enabled ? due.millisecondsSinceEpoch : -1;
    if (_scheduled[r.id] == stamp) return;
    await plugin.cancel(id);
    if (!enabled) {
      _scheduled[r.id] = stamp;
      return;
    }
    await plugin.zonedSchedule(
      id,
      'Recurring transaction',
      'A planned entry is coming up or due today. Open Spendwise to review.',
      due,
      details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
    _scheduled[r.id] = stamp;
  }
}
