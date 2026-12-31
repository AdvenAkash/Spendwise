import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'releases.dart';

final updateServiceProvider = Provider((ref) => UpdateService());
final _checking = NotifierProvider<_Checking, bool>(_Checking.new);

class _Checking extends Notifier<bool> {
  @override
  bool build() => false;

  Future<void> run(BuildContext context, {bool manual = false}) async {
    if (state) return;
    state = true;
    final service = ref.read(updateServiceProvider);
    var error = 'Could not check GitHub. Check your connection and try again.';
    void notify(String message) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
    }

    try {
      final result = await service.check(
        manual: manual,
        now: DateTime.now().toUtc(),
      );
      if (result == null || !context.mounted) return;
      final release = result.update;
      if (release == null) {
        if (manual) notify('Spendwise ${result.installed} is up to date.');
        return;
      }
      if (!manual &&
          (ModalRoute.of(context)?.isCurrent != true ||
              WidgetsBinding.instance.lifecycleState !=
                  AppLifecycleState.resumed)) {
        return;
      }
      final choice = await showDialog<_Choice>(
        context: context,
        builder: (_) => _UpdateDialog(result.installed, release),
      );
      if (choice == null) return;
      manual = true;
      error = 'Could not save your update preference.';
      switch (choice) {
        case _Choice.download:
          error = 'Update download or verification failed. Try again later.';
          final progress = context.mounted
              ? ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Downloading and verifying the update…'),
                  ),
                )
              : null;
          try {
            await service.open(release);
          } finally {
            progress?.close();
          }
        case _Choice.skip:
          await service.save({'skip': release.tag});
        case _Choice.later:
          await service.save({
            'skip': '',
            'later': release.tag,
            'until': DateTime.now()
                .toUtc()
                .add(const Duration(days: 3))
                .toIso8601String(),
          });
      }
    } catch (_) {
      if (manual) notify(error);
    } finally {
      if (ref.mounted) state = false;
    }
  }
}

class UpdateMonitor extends ConsumerStatefulWidget {
  const UpdateMonitor({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<UpdateMonitor> createState() => _UpdateMonitorState();
}

class _UpdateMonitorState extends ConsumerState<UpdateMonitor> {
  late final AppLifecycleListener listener;
  void check() {
    if (mounted) ref.read(_checking.notifier).run(context);
  }

  @override
  void initState() {
    super.initState();
    listener = AppLifecycleListener(onResume: check);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      check();
    });
  }

  @override
  void dispose() {
    listener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class UpdateTile extends ConsumerWidget {
  const UpdateTile({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final busy = ref.watch(_checking);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.system_update_outlined),
      title: const Text('Check for updates'),
      subtitle: Text(
        busy
            ? 'Checking GitHub…'
            : 'GitHub releases · Checked daily when online',
      ),
      onTap: busy
          ? null
          : () => ref.read(_checking.notifier).run(context, manual: true),
    );
  }
}

enum _Choice { download, later, skip }

class _UpdateDialog extends StatelessWidget {
  const _UpdateDialog(this.installed, this.release);
  final String installed;
  final Release release;
  @override
  Widget build(BuildContext context) {
    void choose(_Choice choice) => Navigator.pop(context, choice);
    return AlertDialog(
      icon: const Icon(Icons.system_update_outlined),
      title: const Text('Update available'),
      scrollable: true,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Spendwise ${release.tag}${release.preview ? ' · Pre-release' : ''}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text('Installed version $installed'),
          if (release.notes.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('What’s new', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 6),
            Text(release.notes),
          ],
          const SizedBox(height: 16),
          const Text(
            'Save the verified APK, then open it to approve installation.',
          ),
        ],
      ),
      actionsAlignment: MainAxisAlignment.center,
      actions: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FilledButton.icon(
              onPressed: () => choose(_Choice.download),
              icon: const Icon(Icons.download),
              label: const Text('Update now'),
            ),
            TextButton(
              onPressed: () => choose(_Choice.later),
              child: const Text('Remind me in 3 days'),
            ),
            TextButton(
              onPressed: () => choose(_Choice.skip),
              child: const Text('Skip this version'),
            ),
          ],
        ),
      ],
    );
  }
}
