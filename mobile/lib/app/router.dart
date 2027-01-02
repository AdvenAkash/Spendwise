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
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) {
          final index = shell.currentIndex;
          final compact =
              MediaQuery.sizeOf(context).width < 380 ||
              MediaQuery.textScalerOf(context).scale(12) > 14;
          return UpdateMonitor(
            child: Scaffold(
              // Root editor sheets handle IME insets themselves. Keep the
              // covered tab stable while the keyboard animates above it.
              resizeToAvoidBottomInset: ModalRoute.isCurrentOf(context) ?? true,
              floatingActionButton: index < 2 ? const NewEntry() : null,
              body: SafeArea(child: _TabSwipe(shell: shell)),
              bottomNavigationBar: NavigationBar(
                selectedIndex: index,
                labelBehavior: compact
                    ? NavigationDestinationLabelBehavior.alwaysHide
                    : NavigationDestinationLabelBehavior.alwaysShow,
                animationDuration: const Duration(milliseconds: 150),
                onDestinationSelected: (next) {
                  if (next == index) return;
                  FocusManager.instance.primaryFocus?.unfocus();
                  shell.goBranch(next);
                },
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
        branches: [
          for (final tab in _tabs)
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: tab.$1,
                  builder: (context, state) => Align(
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
              ],
            ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

class _TabSwipe extends StatefulWidget {
  const _TabSwipe({required this.shell});

  final StatefulNavigationShell shell;

  @override
  State<_TabSwipe> createState() => _TabSwipeState();
}

class _TabSwipeState extends State<_TabSwipe> {
  double _distance = 0;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    excludeFromSemantics: true,
    onHorizontalDragStart: (_) => _distance = 0,
    onHorizontalDragUpdate: (event) => _distance += event.delta.dx,
    onHorizontalDragEnd: (event) {
      final speed = event.primaryVelocity ?? 0;
      final fling = speed.abs() >= 500 && speed.sign == _distance.sign;
      if (_distance.abs() < (fling ? 24 : 64)) return;
      final next = widget.shell.currentIndex + (_distance < 0 ? 1 : -1);
      if (next < 0 || next >= _tabs.length) return;
      FocusManager.instance.primaryFocus?.unfocus();
      widget.shell.goBranch(next);
    },
    child: widget.shell,
  );
}
