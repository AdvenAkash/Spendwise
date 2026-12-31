import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/features/ledger/presentation/common.dart';

void main() {
  testWidgets('change account without losing amount or reopening keyboard', (
    tester,
  ) async {
    var account = 'Bank';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, update) => Column(
              children: [
                field('Amount', '', (_) {}, amount: true),
                pick('Account', account, const {
                  'Bank': 'Bank',
                  'Cash': 'Cash',
                }, (value) => update(() => account = value)),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextFormField), '12.34');
    await tester.tap(find.text('Bank'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    await tester.tap(find.text('Cash'));
    await tester.pumpAndSettle();
    expect(account, 'Cash');
    expect(find.text('12.34'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.tap(find.text('Cash'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(account, 'Cash');
  });

  testWidgets('search long options and return a typed column index', (
    tester,
  ) async {
    int? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: pick('Column', selected, {
            for (var i = 0; i < 100; i++) i: 'Column $i',
          }, (value) => selected = value),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('picker:Column')));
    await tester.pumpAndSettle();
    final search = find.byType(TextField);
    final before = tester.getRect(search);
    await tester.enterText(search, 'missing');
    await tester.pumpAndSettle();
    expect(find.text('No matching options'), findsOneWidget);
    expect(tester.getRect(search), before);
    await tester.enterText(find.byType(TextField), 'COLUMN 99');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Column 99'));
    await tester.pumpAndSettle();
    expect(selected, 99);
  });
}
