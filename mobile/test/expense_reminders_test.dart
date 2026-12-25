import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/core/database/database.dart';
import 'package:spendwise/features/planning/data/alerts.dart';
import 'package:spendwise/features/planning/presentation/providers.dart'
    show alertsProvider;
import 'package:spendwise/features/settings/data/expense_reminders.dart';
import 'package:spendwise/features/settings/domain/expense_schedule.dart';
import 'package:spendwise/features/settings/presentation/providers.dart';
import 'package:spendwise/features/settings/presentation/reminders.dart';
import 'package:timezone/data/latest.dart' as zones;
import 'package:timezone/timezone.dart' as tz;

class _Notifications extends Fake implements FlutterLocalNotificationsPlugin {
  final pending = <int, tz.TZDateTime>{};
  int scheduled = 0;
  bool failOnce = false;
  @override
  Future<bool?> initialize(
    InitializationSettings initializationSettings, {
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
    DidReceiveBackgroundNotificationResponseCallback?
    onDidReceiveBackgroundNotificationResponse,
  }) async => true;
  @override
  Future<void> cancel(int id, {String? tag}) async {
    pending.remove(id);
  }

  @override
  Future<void> zonedSchedule(
    int id,
    String? title,
    String? body,
    tz.TZDateTime scheduledDate,
    NotificationDetails notificationDetails, {
    required AndroidScheduleMode androidScheduleMode,
    String? payload,
    DateTimeComponents? matchDateTimeComponents,
  }) async {
    expect(matchDateTimeComponents, DateTimeComponents.time);
    expect(androidScheduleMode, AndroidScheduleMode.inexactAllowWhileIdle);
    if (failOnce) {
      failOnce = false;
      throw StateError('failed');
    }
    scheduled++;
    pending[id] = scheduledDate;
  }
}

class _Alerts extends Alerts {
  final notifications = _Notifications();
  @override
  _Notifications get plugin => notifications;
  bool denied = false;
  int requests = 0;
  @override
  Future<void> allow() async {
    requests++;
    if (denied) throw const FormatException('permission denied');
  }
}

void main() {
  setUpAll(zones.initializeTimeZones);
  test('validates daily times and uses local calendar days across DST', () {
    for (final slots in <List<int>>[
      [],
      [-1],
      [1440],
      [0, 0],
      [1, 2, 3, 4],
    ]) {
      expect(() => ExpenseSchedule(true, slots), throwsFormatException);
    }
    final zone = tz.getLocation('America/New_York');
    final now = tz.TZDateTime(zone, 2026, 3, 7, 13);
    expect(ExpenseSchedule.next(now, 780), tz.TZDateTime(zone, 2026, 3, 8, 13));
    expect(
      ExpenseSchedule.next(now, 781),
      tz.TZDateTime(zone, 2026, 3, 7, 13, 1),
    );
  });
  test(
    'opt in, replace, change zone and disable without touching other alerts',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final alerts = _Alerts();
      final service = ExpenseReminderService(db, alerts);
      final zone = tz.getLocation('Asia/Kolkata');
      final pending = alerts.notifications.pending;
      pending[9] = tz.TZDateTime.now(zone);
      expect((await service.read()).enabled, isFalse);
      expect(alerts.requests, 0);
      await service.save(ExpenseSchedule(true, [1200, 540, 780]), zone);
      expect(pending, hasLength(4));
      final saved = await ExpenseReminderService(db, alerts).read();
      expect(saved.minutes, [540, 780, 1200]);
      await service.restore(saved, tz.UTC);
      expect(pending[-100]!.location, tz.UTC);
      await service.save(ExpenseSchedule(true, [700]), zone);
      expect(pending, hasLength(2));
      expect(pending[-100]!.minute, 40);
      alerts.denied = true;
      await service.save(ExpenseSchedule(false, [700]), zone);
      expect(alerts.requests, 2);
      expect(pending.keys, [9]);
      expect((await service.read()).minutes, [700]);
      // A previous release could leave an Android alarm after disabling.
      pending[-100] = tz.TZDateTime.now(zone);
      final restarted = ExpenseReminderService(db, alerts);
      await restarted.restore(await restarted.read(), zone);
      expect(pending.keys, [9]);
    },
  );
  test(
    'permission denial and scheduling failure preserve existing plan',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final alerts = _Alerts();
      final store = ExpenseReminderService(db, alerts);
      await store.save(ExpenseSchedule(true, [600]), tz.UTC);
      alerts.denied = true;
      await expectLater(
        store.save(ExpenseSchedule(true, [900]), tz.UTC),
        throwsFormatException,
      );
      alerts.denied = false;
      alerts.notifications.failOnce = true;
      await expectLater(
        store.save(ExpenseSchedule(true, [900]), tz.UTC),
        throwsFormatException,
      );
      expect((await store.read()).minutes, [600]);
      expect(alerts.notifications.pending.values.single.hour, 10);
    },
  );
  testWidgets(
    'add, remove and disable reminders without restoring stale times',
    (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      final alerts = _Alerts();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            alertsProvider.overrideWithValue(alerts),
          ],
          child: MaterialApp(
            home: Scaffold(body: ReminderTile(tz.getLocation('Asia/Kolkata'))),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Off'), findsOneWidget);
      await tester.tap(find.text('Expense reminders'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.schedule), findsNWidgets(2));
      await tester.tap(find.text('Add time'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('Add time'), findsNothing);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(alerts.notifications.pending, hasLength(3));
      expect((await ExpenseReminderService(db, alerts).read()).minutes, [
        540,
        780,
        1200,
      ]);
      await tester.tap(find.text('Expense reminders'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.remove_circle_outline).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(alerts.notifications.pending, hasLength(2));
      final beforeDisable = alerts.notifications.scheduled;
      await tester.tap(find.text('Expense reminders'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Off'), findsOneWidget);
      expect(alerts.notifications.pending, isEmpty);
      expect(alerts.notifications.scheduled, beforeDisable);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
      await db.close();
    },
  );
}
