import '../features/updates/update_view.dart';
import '../features/transactions/presentation/entry.dart';
import '../features/transactions/presentation/history.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../features/analytics/presentation/analytics.dart';
import '../features/dashboard/presentation/home.dart';
import '../features/settings/presentation/settings_view.dart';

import '../features/sync/view.dart';

const _tabs = [
  ('/', 'Home', Icons.home_outlined, Home()),
  ('/transactions', 'Transactions', Icons.swap_horiz_rounded, History()),
  ('/analytics', 'Analytics', Icons.donut_large_rounded, Analytics()),
  ('/settings', 'Settings', Icons.tune_rounded, SettingsView()),
];

final routerProvider = Provider((ref) {
  final router = GoRouter(
    onException: (context, state, router) => router.go('/'),
    routes: [
      GoRoute(path: '/sync', builder: (_, _) => const SyncView()),
      ShellRoute(
        builder: (context, state, child) {
          final index = _tabs.indexWhere((tab) => tab.$1 == state.uri.path);
          final compact =
              MediaQuery.sizeOf(context).width < 380 ||
              MediaQuery.textScalerOf(context).scale(12) > 14;
          return UpdateMonitor(
            child: Scaffold(
              floatingActionButton: index < 2 ? const NewEntry() : null,
              body: SafeArea(child: child),
              bottomNavigationBar: NavigationBar(
                selectedIndex: index,
                labelBehavior: compact
                    ? NavigationDestinationLabelBehavior.alwaysHide
                    : NavigationDestinationLabelBehavior.alwaysShow,
                onDestinationSelected: (i) => context.go(_tabs[i].$1),
                destinations: [
                  for (final tab in _tabs)
                    NavigationDestination(
                      icon: Icon(tab.$3),
                      label: tab.$2,
                      tooltip: tab.$2,
                    ),
                ],
              ),
            ),
          );
        },
        routes: [
          for (final tab in _tabs)
            GoRoute(
              path: tab.$1,
              pageBuilder: (context, state) => CustomTransitionPage<void>(
                key: state.pageKey,
                transitionDuration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 200),
                transitionsBuilder: (context, animation, secondary, child) =>
                    FadeTransition(opacity: animation, child: child),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 680),
                    child: tab.$1 == '/transactions'
                        ? Padding(
                            padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Semantics(
                                  header: true,
                                  child: Text(
                                    tab.$2,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.headlineLarge,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Expanded(child: tab.$4),
                              ],
                            ),
                          )
                        : ListView(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 28,
                            ),
                            children: [
                              Semantics(
                                header: true,
                                child: Text(
                                  tab.$1 == '/' ? 'Spendwise' : tab.$2,
                                  style: Theme.of(
                                    context,
                                  ).textTheme.headlineLarge,
                                ),
                              ),
                              const SizedBox(height: 24),
                              tab.$4,
                            ],
                          ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
