import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../features/settings/presentation/providers.dart';
import '../features/settings/presentation/reminders.dart';
import '../features/planning/presentation/providers.dart' show alertMonitor;
import '../features/sync/controller.dart';
import 'router.dart';
import 'theme.dart';
import '../features/dashboard/presentation/summary_widget.dart';
import '../features/settings/presentation/personalization.dart';

class Spendwise extends ConsumerWidget {
  const Spendwise({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(settingsProvider);
    final display = ref.watch(displayProvider);
    ref.watch(summaryWidgetMonitor);
    if (state.hasValue) {
      ref.watch(alertMonitor);
      ref.watch(expenseReminderMonitor);
      ref.watch(syncProvider.notifier);
    }
    return MaterialApp.router(
      title: 'Spendwise',
      debugShowCheckedModeBanner: false,
      theme: spendwiseTheme(Brightness.light, display),
      darkTheme: spendwiseTheme(Brightness.dark, display),
      themeMode: ThemeMode.values.byName(
        state.value?.appearance.name ?? 'system',
      ),
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) => state.when(
        data: (_) => child!,
        loading: () => const Scaffold(
          body: Center(
            child: CircularProgressIndicator(
              semanticsLabel: 'Opening local storage',
            ),
          ),
        ),
        error: (_, _) => Scaffold(
          body: SafeArea(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Could not open local storage.'),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () {
                      ref.invalidate(databaseProvider);
                      ref.invalidate(settingsProvider);
                    },
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
