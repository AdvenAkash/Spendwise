import 'dart:async';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../ledger/presentation/providers.dart';
import '../../settings/presentation/personalization.dart';

// Never pass masked totals, account names or transactions to the launcher.
Map<String, Object> summarySnapshot(Book? book, DisplayPreferences display) => {
  'accent': display.accent.banner,
  if (book != null) ...{
    'month': DateFormat('MMM yyyy', book.locale).format(book.start),
    'expires': book.end.millisecondsSinceEpoch,
    if (!book.hidden && display.has(DisplayOption.widgetAmounts)) ...{
      'income': book.format(book.income),
      'expense': book.format(book.expense),
    },
  },
};

Future<void> _publish(Map<String, Object> snapshot) async {
  try {
    await DisplayPreferences.channel.invokeMethod<void>('summary', snapshot);
  } on MissingPluginException {
    // No Android launcher in desktop tests.
  } on PlatformException {
    // A launcher failure must not prevent ledger use.
  }
}

final summaryWidgetMonitor = Provider<void>((ref) {
  final display = ref.watch(displayProvider);
  final source = bookProvider(null);
  final state = ref.watch(source);
  final book = state.hasError ? null : state.value;
  unawaited(_publish(summarySnapshot(book, display)));
  if (book == null || state.isLoading) return;
  final timer = Timer(book.end.difference(DateTime.now()), () {
    ref.invalidate(source);
  });
  ref.onDispose(timer.cancel);
});
