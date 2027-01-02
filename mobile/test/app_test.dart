import 'package:spendwise/features/updates/releases.dart';
import 'package:intl/intl.dart';
import 'package:drift/native.dart';
import 'package:spendwise/core/database/database.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/app.dart';
import 'package:spendwise/features/transactions/presentation/extras.dart';
import 'package:spendwise/features/ledger/presentation/providers.dart'
    show bookProvider, ledgerProvider, Currency, LedgerEntry, Money, EntryKind;

import 'package:spendwise/features/transactions/presentation/history.dart';
import 'package:spendwise/features/settings/domain/settings.dart';
import 'package:spendwise/features/settings/presentation/providers.dart';
import 'package:spendwise/features/settings/presentation/personalization.dart';
import 'package:spendwise/app/theme.dart';

class TestSettings implements SettingsRepository {
  TestSettings({this.fail = false});
  bool fail;
  final changes = StreamController<Settings>.broadcast();
  Appearance appearance = Appearance.system;
  @override
  Stream<Settings> watch() async* {
    if (fail) throw StateError('private details');
    yield (appearance: appearance, currency: 'INR', locale: 'en-IN');
    yield* changes.stream;
  }

  @override
  Future<void> setAppearance(Appearance value) async {
    appearance = value;
    changes.add((appearance: value, currency: 'INR', locale: 'en-IN'));
  }
}

void main() {
  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  }

  Future<void> start(WidgetTester tester, TestSettings settings) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      UpdateService.channel,
      (call) async => {
        'version': '0.1.2',
        'last': DateTime.now().toUtc().toIso8601String(),
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) {
            final db = AppDatabase(NativeDatabase.memory());
            ref.onDispose(db.close);
            return db;
          }),
          repositoryProvider.overrideWith((ref) {
            ref.onDispose(settings.changes.close);
            return settings;
          }),
        ],
        child: const Spendwise(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('split an expense and mark a share settled', (tester) async {
    await start(tester, TestSettings());
    final ctx = tester.element(find.text('Home').first);
    final scope = ProviderScope.containerOf(ctx, listen: false);
    final b = scope.read(bookProvider(null)).requireValue;
    final e = LedgerEntry(
      id: 'bill',
      accountId: 'cash',
      amount: Money(1001, b.currency),
      kind: EntryKind.expense,
      occurredAt: DateTime.now(),
    );
    Navigator.of(
      ctx,
      rootNavigator: true,
    ).push(MaterialPageRoute<void>(builder: (_) => EntryExtras(b, e)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Split expense'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Sam');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Still owed to you · ₹5.00'), findsOneWidget);
    await tester.tap(find.text('Sam'));
    await tester.pumpAndSettle();
    expect(find.text('Still owed to you · ₹0.00'), findsOneWidget);
    expect(find.text('Attach receipt'), findsOneWidget);
    await finish(tester);
  });
  testWidgets('reminders remain available without notification reading', (
    tester,
  ) async {
    await start(tester, TestSettings());
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Payment suggestions'), findsNothing);
    expect(find.text('Local profiles'), findsOneWidget);
    final reminders = find.text('Expense reminders');
    await tester.ensureVisible(reminders);
    await tester.pumpAndSettle();
    await tester.tap(reminders);
    await tester.pumpAndSettle();
    expect(find.byType(SwitchListTile), findsWidgets);
    await finish(tester);
  });
  testWidgets('hidden amounts also hide plans and spending patterns', (
    tester,
  ) async {
    await start(tester, TestSettings());
    await tester.tap(find.byTooltip('Hide amounts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Analytics'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Plan & review'));
    await tester.pumpAndSettle();
    expect(
      find.text('Show amounts on Home to review your plans.'),
      findsOneWidget,
    );
    expect(find.text('Daily spending'), findsNothing);
    expect(find.textContaining('₹'), findsNothing);
    await finish(tester);
  });
  testWidgets('loan tracker records and undoes repayment', (tester) async {
    await start(tester, TestSettings());
    Future<void> tap(String label) async {
      final target = find.text(label).last;
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap('Analytics');
    await tap('Plan & review');
    await tap('Loans');
    await tap('Add loan or IOU');
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.first, 'Bank');
    await tester.enterText(fields.at(1), '100');
    await tester.enterText(fields.at(2), '60');
    await tap('First EMI · Choose date');
    await tap('OK');
    await tap('Save');
    await tap('Record payment');
    await tester.enterText(fields.last, '10');
    await tap('Save');
    expect(find.textContaining('To repay · ₹50.00'), findsOneWidget);
    await tap('Payments (1)');
    await tap('Undo last payment');
    await tap('Undo');
    expect(find.textContaining('To repay · ₹100.00'), findsOneWidget);
    await finish(tester);
  });
  testWidgets('compact plan review creates, updates and deletes a goal', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await start(tester, TestSettings());
    Future<void> tap(String label) async {
      final item = find.text(label).last;
      await tester.ensureVisible(item);
      await tester.pumpAndSettle();
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    await tap('Analytics');
    await tap('Plan & review');
    expect(find.text('Daily allowance'), findsOneWidget);
    await tap('Set budget');
    await tap('Add budget');
    await tester.enterText(find.byType(TextFormField).first, '900');
    await tap('Save');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Projected month total'), findsOneWidget);
    expect(find.text('Manage budgets'), findsOneWidget);
    await tester.drag(find.text('Projected month total'), const Offset(0, 600));
    await tester.pumpAndSettle();
    await tap('Last month');
    expect(find.text('Daily allowance'), findsNothing);
    await tap('Goals');
    await tap('Add goal');
    final inputs = find.byType(TextFormField);
    await tester.enterText(inputs.first, 'Holiday');
    await tester.enterText(inputs.at(1), '500');
    await tester.enterText(inputs.at(2), '125');
    await tap('Save');
    expect(find.textContaining('25%'), findsOneWidget);
    await tap('Update progress');
    await tester.enterText(inputs.at(2), '500');
    await tap('Save');
    expect(find.text('Goal reached'), findsOneWidget);
    await tester.tap(find.byTooltip('Delete goal'));
    await tester.pumpAndSettle();
    await tap('Delete');
    expect(find.text('No savings goals yet'), findsOneWidget);
    await tap('Bills');
    expect(find.text('No upcoming bills'), findsOneWidget);
    await tap('Manage recurring entries');
    expect(find.text('Recurring'), findsOneWidget);
    await finish(tester);
  });
  testWidgets('compact personalization handles a failed save and retry', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var attempts = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      DisplayPreferences.channel,
      (call) async {
        if (++attempts == 1) throw Exception('write unavailable');
        return null;
      },
    );
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: PersonalizePage())),
    );
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not save preferences'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    await finish(tester);
  });

  testWidgets('personalization persists and respects hidden amounts', (
    tester,
  ) async {
    List<String>? stored;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      DisplayPreferences.channel,
      (call) async {
        if (call.method == 'save') {
          stored = List<String>.from(call.arguments as List);
        }
        return call.method == 'read' ? stored : null;
      },
    );
    await start(tester, TestSettings());
    Future<void> tap(String text) async {
      final item = find.text(text).last;
      await tester.ensureVisible(item);
      await tester.pumpAndSettle();
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    await tap('Add account');
    await tester.enterText(find.byType(TextFormField).first, 'Travel wallet');
    await tester.tap(find.byTooltip('travel icon'));
    await tester.pumpAndSettle();
    await tap('Save');
    await tap('Settings');
    await tap('Personalize');
    await tap('Teal');
    await tap('AMOLED black');
    await tap('Account balances');
    await tap('Recent activity');
    await tap('Save changes');
    await tap('Home');
    expect(find.text('Recent activity'), findsNothing);
    expect(find.text('Travel wallet'), findsOneWidget);
    expect(find.byIcon(Icons.flight), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Hide amounts'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Hide amounts'));
    await tester.pumpAndSettle();
    expect(find.textContaining('₹'), findsNothing);
    final saved = await DisplayPreferences.load();
    expect(saved.accent, Accent.teal);
    expect(saved.has(DisplayOption.recent), isFalse);
    expect(saved.has(DisplayOption.accounts), isTrue);
    expect(
      spendwiseTheme(Brightness.dark, saved).scaffoldBackgroundColor,
      Colors.black,
    );
    expect(
      spendwiseTheme(Brightness.light, saved).scaffoldBackgroundColor,
      isNot(Colors.black),
    );
    await finish(tester);
  });

  testWidgets(
    'tab taps release search focus and currency changes clear amount filters',
    (tester) async {
      await start(tester, TestSettings());
      final container = ProviderScope.containerOf(
        tester.element(find.text('Home').first),
        listen: false,
      );
      await tester.tap(find.text('Transactions').last);
      await tester.pumpAndSettle();
      await tester.showKeyboard(find.byType(TextField).first);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.tap(find.text('Home').last);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isFalse);
      await tester.tap(find.text('Transactions').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Filter & sort'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Minimum amount'),
        '12.50',
      );
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(find.text('Clear filters'), findsOneWidget);
      await container
          .read(ledgerProvider)
          .preferences(Currency.jpy, 'en-IN', 'Asia/Kolkata');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Clear filters'), findsNothing);
      await finish(tester);
    },
  );
  testWidgets('swipe left through tabs and right back without wrapping', (
    tester,
  ) async {
    await start(tester, TestSettings());
    Future<void> swipe(Offset delta, int expected) async {
      await tester.dragFrom(const Offset(360, 64), delta);
      await tester.pumpAndSettle();
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        expected,
      );
    }

    const left = Offset(-180, 0);
    const right = Offset(180, 0);
    await swipe(right, 0);
    await swipe(const Offset(-32, 0), 0);
    await swipe(const Offset(4, 100), 0);
    expect(find.byType(History, skipOffstage: false), findsNothing);
    await swipe(left, 1);
    final history = tester.state(find.byType(History));
    for (final index in [2, 3, 3]) {
      await swipe(left, index);
    }
    for (final index in [2, 1]) {
      await swipe(right, index);
    }
    expect(tester.state(find.byType(History)), same(history));
    await swipe(right, 0);
    await finish(tester);
  });

  testWidgets('sync is opt-in and validates credentials locally', (
    tester,
  ) async {
    await start(tester, TestSettings());
    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Cloud sync'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cloud sync'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Sign in and sync'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign in and sync'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid email'), findsOneWidget);
    expect(find.text('Use 12–128 characters'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('home actions have labels and Android touch targets', (
    tester,
  ) async {
    await start(tester, TestSettings());
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();
    expect(find.text('Monthly Summary'), findsOneWidget);
    expect(find.text('N/A'), findsOneWidget);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await finish(tester);
  });
  testWidgets('all destinations and appearance modes', (tester) async {
    final repository = TestSettings();
    await start(tester, repository);
    expect(find.text('No accounts yet'), findsOneWidget);
    for (final label in [
      'View all',
      'Analytics',
      'Settings',
      'Dark',
      'Light',
      'System',
      'Home',
    ]) {
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
      if (label == 'View all') {
        expect(find.textContaining('date order'), findsOneWidget);
      }
      if (label == 'Analytics') {
        expect(find.text('No trends yet'), findsOneWidget);
      }
      if (['Dark', 'Light', 'System'].contains(label)) {
        expect(repository.appearance.name, label.toLowerCase());
        expect(
          Theme.of(tester.element(find.byType(NavigationBar))).brightness,
          label == 'Dark' ? Brightness.dark : Brightness.light,
        );
      }
    }
    expect(find.text('No accounts yet'), findsOneWidget);
    await finish(tester);
  });
  testWidgets('account stays anchored across keyboard and category changes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await start(tester, TestSettings());
    await tester.tap(find.text('Add account'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Wallet');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('New transaction'));
    await tester.pumpAndSettle();
    final account = find.byKey(const ValueKey('picker:Account'));
    final initial = tester.getRect(account);
    final accountWidget = tester.widget(account);
    for (final inset in [160.0, 330.0, 0.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: inset);
      await tester.pumpAndSettle();
      expect(tester.getRect(account), initial);
      expect(identical(accountWidget, tester.widget(account)), isTrue);
      expect(initial.bottom, lessThan(tester.getTopLeft(find.text('Save')).dy));
      expect(account.hitTestable(), findsOneWidget);
    }
    await tester.tap(find.text('All categories'));
    await tester.pumpAndSettle();
    expect(tester.getRect(account), initial);
    await tester.tap(account);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wallet').last);
    await tester.pumpAndSettle();
    expect(tester.getRect(account), initial);
    await finish(tester);
  });

  testWidgets('favouriting a category moves it to the front of quick entry', (
    tester,
  ) async {
    await start(tester, TestSettings());
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder.first);
      await tester.pumpAndSettle();
      await tester.tap(finder.first);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Add account'));
    await tester.enterText(find.byType(TextFormField).first, 'Wallet');
    await tap(find.text('Save'));
    await tap(find.text('Categories'));
    await tap(find.byTooltip('Favourite Groceries'));
    expect(find.byTooltip('Unfavourite Groceries'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(find.byTooltip('New transaction'));
    final grocery = tester.getTopLeft(find.text('Groceries'));
    final food = tester.getTopLeft(find.text('Food and Dining'));
    expect(grocery.dy < food.dy || grocery.dx < food.dx, isTrue);
    await finish(tester);
  });

  testWidgets('calculator, reusable draft, calendar and history icon swipes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await start(tester, TestSettings());
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder.first);
      await tester.pumpAndSettle();
      await tester.tap(finder.first);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Add account'));
    await tester.enterText(find.byType(TextFormField).first, 'Travel');
    await tap(find.text('Save'));
    await tap(find.byTooltip('New transaction'));
    await tap(find.byTooltip('Calculator'));
    for (final key in ['6', '×', '7', 'Use amount']) {
      await tap(find.text(key));
    }
    expect(find.text('42.00'), findsOneWidget);
    await tap(find.text('Food and Dining'));
    await tap(find.text('Save'));
    await tap(find.byTooltip('Transaction actions'));
    await tap(find.text('Save as template'));
    await tester.enterText(find.byType(TextFormField).first, 'Snack');
    await tap(find.text('Save'));
    await tap(find.byTooltip('New transaction'));
    await tap(find.byTooltip('Templates'));
    await tap(find.text('Snack'));
    expect(find.text('42.00'), findsOneWidget);
    await tap(find.text('Save'));
    expect(find.text('−₹84.00'), findsOneWidget);
    await tap(find.text('View all'));
    await tap(find.byTooltip('Calendar'));
    expect(find.text('Dots mark days with transactions.'), findsOneWidget);
    final today = DateTime.now().toUtc().add(
      const Duration(hours: 5, minutes: 30),
    );
    await tap(find.text('${today.day}'));
    expect(find.byTooltip('Transaction actions'), findsNWidgets(2));
    await tester.drag(find.byType(CircleAvatar).first, const Offset(150, 0));
    await tester.pumpAndSettle();
    expect(find.text('Edit transaction'), findsOneWidget);
    Navigator.pop(tester.element(find.text('Edit transaction')));
    await tester.pumpAndSettle();
    await tester.drag(
      find.byTooltip('Transaction actions').first,
      const Offset(-150, 0),
    );
    await tester.pumpAndSettle();
    expect(find.text('Delete transaction?'), findsOneWidget);
    await tap(find.text('Cancel'));
    expect(find.byTooltip('Transaction actions'), findsNWidgets(2));
    await finish(tester);
  });

  testWidgets('create account, quick expense, delete and undo', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await start(tester, TestSettings());
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder.first);
      await tester.pumpAndSettle();
      await tester.tap(finder.first);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Add account'));
    await tester.enterText(find.byType(TextFormField).first, 'Cash box');
    await tester.enterText(find.byType(TextFormField).last, '500');
    await tap(find.text('Save'));
    expect(find.text('No transactions yet'), findsOneWidget);
    await tap(find.byTooltip('New transaction'));
    await tester.enterText(find.byType(TextFormField).first, '125.25');
    await tap(find.text('Food and Dining'));
    await tap(find.text('Save'));
    expect(find.text('−₹125.25'), findsOneWidget);
    expect(find.text('+₹125.25'), findsOneWidget);
    await tap(find.byTooltip('Hide amounts'));
    expect(find.text('−₹125.25'), findsNothing);
    expect(find.text('+₹125.25'), findsNothing);
    await tap(find.byTooltip('Show amounts'));
    await tap(find.byTooltip('Next month'));
    expect(find.text('No transactions yet'), findsOneWidget);
    expect(find.text('−₹125.25'), findsOneWidget);
    await tap(find.byIcon(Icons.expand_more));
    await tap(find.byTooltip('Previous year'));
    await tap(find.text('Jan'));
    expect(find.text('No transactions yet'), findsOneWidget);
    await tap(find.byIcon(Icons.expand_more));
    await tap(find.byTooltip('Next year'));
    final next = DateTime.now().toUtc().add(
      const Duration(hours: 5, minutes: 30),
    );
    await tap(
      find.text(
        DateFormat.MMM('en-IN').format(DateTime(next.year, next.month + 1)),
      ),
    );
    await tap(find.byTooltip('Previous month'));
    await tap(find.byTooltip('Transaction actions'));
    await tap(find.text('Delete'));
    expect(find.text('No transactions yet'), findsOneWidget);
    await tap(find.text('Undo'));
    expect(find.text('−₹125.25'), findsOneWidget);
    await tap(find.text('Analytics').last);
    expect(find.text('Net cash flow'), findsOneWidget);
    expect(find.text('−₹125.25'), findsOneWidget);
    await tap(find.text('Food and Dining').last);
    expect(find.byTooltip('Transaction actions'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(find.text('Weekly'));
    await tap(find.text('Balance'));
    expect(find.text('Closing balance'), findsOneWidget);
    await tap(find.text('This month'));
    await tap(find.text('Today'));
    expect(find.text('Today'), findsOneWidget);
    await finish(tester);
  });
  testWidgets('monthly budget, recurring form and report destinations', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await start(tester, TestSettings());
    Future<void> tap(String label) async {
      final target = find.text(label).last;
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap('Add account');
    await tester.enterText(find.byType(TextFormField).first, 'Wallet');
    await tap('Save');
    await tap('Budgets');
    await tap('Add budget');
    await tester.enterText(find.byType(TextFormField).first, '100');
    await tap('Save');
    expect(find.text('0% · NORMAL'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap('Recurring');
    await tap('Add rule');
    await tester.enterText(find.byType(TextFormField).first, '80');
    final categoryPicker = find.byKey(const ValueKey('picker:Category'));
    await tester.ensureVisible(categoryPicker);
    await tester.pumpAndSettle();
    await tester.tap(categoryPicker);
    await tester.pumpAndSettle();
    await tap('Food and Dining');
    await tap('Save');
    await tap('Confirm & record');
    expect(find.text('Confirm & record'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('80% · WARNING'), findsOneWidget);
    await tap('Settings');
    await tap('Reports & import');
    expect(find.textContaining('Preview · 1'), findsOneWidget);
    await tap('PDF');
    await tap('Import CSV');
    expect(find.text('Choose CSV'), findsOneWidget);
    await finish(tester);
  });
  testWidgets('storage errors are private and retry recovers', (tester) async {
    final repository = TestSettings(fail: true);
    await start(tester, repository);
    expect(find.textContaining('private details'), findsNothing);
    repository.fail = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('No accounts yet'), findsOneWidget);
    await finish(tester);
  });
  testWidgets('narrow display and double text scale', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await start(tester, TestSettings());
    await tester.tap(find.byIcon(Icons.tune_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Appearance'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await finish(tester);
  });
}
