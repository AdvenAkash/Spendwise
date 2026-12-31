import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/app.dart';
import 'package:spendwise/core/database/database.dart';
import 'package:spendwise/features/settings/presentation/providers.dart';
import '../test_driver/large_ledger.dart' show seedLargeLedger;

void main() {
  testWidgets('10k history scroll, debounced search and transaction keyboard', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());

    await seedLargeLedger(db);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const Spendwise(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Transactions').last);
    await tester.pumpAndSettle();
    expect(find.text('Test entry 1'), findsOneWidget);
    expect(find.text('Test entry 10000'), findsNothing);
    await tester.drag(find.byType(ListView).last, const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(find.text('Test entry 1'), findsNothing);
    final search = find.byType(TextField).first;
    Future<void> checkPage(String anchor, String next) async {
      final list = find.byType(ListView).last;
      final scroll = find
          .descendant(of: list, matching: find.byType(Scrollable))
          .first;
      await tester.scrollUntilVisible(
        find.text('Load more'),
        470,
        scrollable: scroll,
      );
      await tester.pumpAndSettle();
      final before = tester.getTopLeft(find.text(anchor));
      await tester.tap(find.text('Load more'));
      await tester.pumpAndSettle();
      expect(find.text(anchor), findsOneWidget);
      expect(tester.getTopLeft(find.text(anchor)), before);
      await tester.drag(list, const Offset(0, -180));
      await tester.pumpAndSettle();
      expect(find.text(next), findsOneWidget);
    }

    await checkPage('Test entry 40', 'Test entry 41');
    await tester.enterText(search, '10');
    await tester.pump(const Duration(milliseconds: 210));
    await tester.pumpAndSettle();
    await checkPage('Test entry 1019', 'Test entry 1020');
    await tester.enterText(search, 'unmatched');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(search, 'entry 10000');
    await tester.pump(const Duration(milliseconds: 210));
    await tester.pumpAndSettle();
    expect(find.text('Test entry 10000'), findsOneWidget);
    await tester.tap(find.byTooltip('New transaction'));
    await tester.pumpAndSettle();
    final account = find.byKey(const ValueKey('picker:Account'));
    final bounds = tester.getRect(account);
    for (final height in [110.0, 220.0, 330.0, 0.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: height);
      await tester.pumpAndSettle();
      expect(tester.getRect(account), bounds);
      expect(account.hitTestable(), findsOneWidget);
    }
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.tap(find.text('Test entry 10000'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 330);
    await tester.pumpAndSettle();
    expect(find.text('Edit transaction'), findsOneWidget);
    expect(find.byType(FloatingActionButton).hitTestable(), findsNothing);
    expect(find.text('Save').hitTestable(), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
    await db.close();
  });
}
