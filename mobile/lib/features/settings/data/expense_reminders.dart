import 'package:timezone/timezone.dart' as tz;
import '../../../core/database/database.dart';
import '../../planning/data/alerts.dart';
import '../domain/expense_schedule.dart';

class ExpenseReminderService {
  ExpenseReminderService(this.db, this.alerts);
  final AppDatabase db;
  final Alerts alerts;
  String? _applied;

  Future<ExpenseSchedule> read() async {
    final row = await db.select(db.expenseReminders).getSingleOrNull();
    if (row == null) return ExpenseSchedule.defaults;
    return ExpenseSchedule(row.enabled, row.minutes.split(',').map(int.parse));
  }

  Future<void> restore(ExpenseSchedule plan, tz.Location zone) async {
    final key = '${zone.name}/${plan.minutes.join(",")}';
    if (plan.enabled && _applied != key) {
      await alerts.expenseReminders(plan, zone);
      _applied = key;
    }
  }

  Future<void> save(ExpenseSchedule plan, tz.Location zone) async {
    final previous = await read();
    if (plan.enabled) await alerts.allow();
    try {
      await alerts.expenseReminders(plan, zone);
      await db
          .into(db.expenseReminders)
          .insertOnConflictUpdate(
            ExpenseReminder(
              singleton: 1,
              enabled: plan.enabled,
              minutes: plan.minutes.join(','),
            ),
          );
      _applied = plan.enabled ? '${zone.name}/${plan.minutes.join(",")}' : null;
    } catch (_) {
      _applied = null;
      try {
        await alerts.expenseReminders(previous, zone);
      } catch (_) {
        throw const FormatException(
          'Could not restore reminders. Check notification settings and try again.',
        );
      }
      throw const FormatException(
        'Could not save reminders. Check notifications and retry.',
      );
    }
  }
}
