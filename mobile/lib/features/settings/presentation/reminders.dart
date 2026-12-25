import 'package:flutter/material.dart';
import 'package:timezone/timezone.dart' as tz;
import '../../ledger/presentation/common.dart';
import '../../planning/presentation/providers.dart' show alertsProvider;
import '../data/expense_reminders.dart';
import '../domain/expense_schedule.dart';
import 'providers.dart';

final reminderStoreProvider = Provider(
  (ref) => ExpenseReminderService(
    ref.watch(databaseProvider),
    ref.watch(alertsProvider),
  ),
);
final expenseScheduleProvider = FutureProvider(
  (ref) => ref.watch(reminderStoreProvider).read(),
  retry: (_, _) => null,
);
final expenseReminderMonitor = FutureProvider<void>((ref) async {
  // Riverpod retains the previous value while reloading after Save.
  final schedule = ref.watch(expenseScheduleProvider);
  if (schedule.isLoading || schedule.hasError) return;
  final plan = schedule.requireValue;
  final zone = ref.watch(
    bookProvider(null).select((state) => state.value?.zone),
  );
  if (zone != null) {
    await ref.watch(reminderStoreProvider).restore(plan, zone);
  }
}, retry: (_, _) => null);

TimeOfDay _clock(int minutes) =>
    TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60);

class ReminderTile extends ConsumerWidget {
  const ReminderTile(this.zone, {super.key});
  final tz.Location zone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(expenseScheduleProvider);
    final monitor = ref.watch(expenseReminderMonitor);
    return state.when(
      loading: () =>
          const LinearProgressIndicator(semanticsLabel: 'Loading reminders'),
      error: (_, _) => TextButton(
        onPressed: () => ref.invalidate(expenseScheduleProvider),
        child: const Text('Retry loading expense reminders'),
      ),
      data: (plan) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(
          plan.enabled
              ? Icons.notifications_active_outlined
              : Icons.notifications_none,
        ),
        title: const Text('Expense reminders'),
        subtitle: Text(
          monitor.hasError
              ? 'Check notifications and save again'
              : plan.enabled
              ? plan.minutes.map((m) => _clock(m).format(context)).join(' · ')
              : 'Off',
        ),
        onTap: () => _edit(context, ref, plan),
      ),
    );
  }

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    ExpenseSchedule plan,
  ) async {
    var enabled = plan.enabled;
    final times = [...plan.minutes];
    final store = ref.read(reminderStoreProvider);
    await editor(
      context,
      'Expense reminders',
      (ctx, refresh) {
        Future<void> pickTime([int? index]) async {
          final suggestion = index == null
              ? [540, 780, 1200].firstWhere((m) => !times.contains(m))
              : times[index];
          final picked = await showTimePicker(
            context: ctx,
            initialTime: _clock(suggestion),
          );
          if (picked == null || !ctx.mounted) return;
          final minute = picked.hour * 60 + picked.minute;
          refresh(() {
            if (index == null) {
              times.add(minute);
            } else {
              times[index] = minute;
            }
            times.sort();
          });
        }

        return [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Remind me to log expenses'),
            value: enabled,
            onChanged: (value) => refresh(() => enabled = value),
          ),
          if (enabled) ...[
            Text('Every day · ${zone.name}'),
            for (var i = 0; i < times.length; i++)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.schedule),
                title: Text(_clock(times[i]).format(ctx)),
                onTap: () => pickTime(i),
                trailing: times.length == 1
                    ? null
                    : IconButton(
                        tooltip: 'Remove ${_clock(times[i]).format(ctx)}',
                        onPressed: () => refresh(() => times.removeAt(i)),
                        icon: const Icon(Icons.remove_circle_outline),
                      ),
              ),
            if (times.length < 3)
              OutlinedButton.icon(
                onPressed: () => pickTime(),
                icon: const Icon(Icons.add),
                label: const Text('Add time'),
              ),
            const Text(
              'Choose up to three times. Android may delay reminders to save battery.',
            ),
          ],
        ];
      },
      () async {
        final next = ExpenseSchedule(enabled, enabled ? times : plan.minutes);
        await store.save(next, zone);
        if (context.mounted) ref.invalidate(expenseScheduleProvider);
      },
    );
  }
}
