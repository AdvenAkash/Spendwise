import 'package:flutter/material.dart';
import '../../../core/database/cipher.dart' show ledgerVault;
import '../../../app/app.dart';
import '../../../core/database/database.dart' show AppDatabase;
import '../../dashboard/presentation/summary_widget.dart';
import 'reminders.dart' show expenseReminderMonitor, reminderStoreProvider;
import '../../ledger/presentation/common.dart';
import '../../planning/presentation/providers.dart'
    show alertsProvider, alertMonitor;
import '../../sync/controller.dart';
import '../domain/profiles.dart';
import 'personalization.dart';
import 'providers.dart' show activeLedger;

const _storage = ledgerVault;
const _key = 'ledger_index_v1';
final profileList = Provider((ref) => const Profiles());
final changeProfiles = Provider<Future<void> Function(Profiles)>(
  (ref) => (_) async {
    throw const FormatException('Profiles unavailable.');
  },
);

class ProfileHost extends StatefulWidget {
  const ProfileHost({super.key});
  @override
  State<ProfileHost> createState() => _ProfileHostState();
}

class _ProfileHostState extends State<ProfileHost> {
  Profiles? profiles;
  DisplayPreferences? display;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    open();
  }

  Future<void> open() async {
    try {
      final (raw, prefs) = await (
        _storage.read(key: _key),
        DisplayPreferences.load(),
      ).wait;
      final value = raw == null ? const Profiles() : Profiles.decode(raw);
      if (mounted) {
        setState(() {
          profiles = value;
          display = prefs;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => failed = true);
      }
    }
  }

  Future<void> change(Profiles next) async {
    final prefs = await DisplayPreferences.load();
    await _storage.write(key: _key, value: next.encode());
    if (mounted) {
      setState(() {
        profiles = next;
        display = prefs;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = profiles;
    if (current == null) {
      return MaterialApp(
        home: Scaffold(
          body: Center(
            child: failed
                ? TextButton(
                    onPressed: open,
                    child: const Text('Could not load profiles. Retry'),
                  )
                : const CircularProgressIndicator(),
          ),
        ),
      );
    }
    return ProviderScope(
      key: ValueKey(current.active),
      overrides: [
        initialDisplay.overrideWithValue(display!),
        activeLedger.overrideWithValue(current.active),
        profileList.overrideWithValue(current),
        changeProfiles.overrideWithValue(change),
      ],
      child: const Spendwise(),
    );
  }
}

class ProfilesTile extends ConsumerWidget {
  const ProfilesTile({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profiles = ref.watch(profileList);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.switch_account_outlined),
      title: const Text('Local profiles'),
      subtitle: Text(profiles.names[profiles.active]!),
      onTap: () => Navigator.of(
        context,
        rootNavigator: true,
      ).push(MaterialPageRoute<void>(builder: (_) => const _ProfilesPage())),
    );
  }
}

class _ProfilesPage extends ConsumerStatefulWidget {
  const _ProfilesPage();
  @override
  ConsumerState<_ProfilesPage> createState() => _ProfilesPageState();
}

class _ProfilesPageState extends ConsumerState<_ProfilesPage> {
  bool switching = false;
  @override
  Widget build(BuildContext context) {
    final profiles = ref.watch(profileList);
    final update = ref.watch(changeProfiles);
    void name([String? id]) {
      var value = profiles.names[id] ?? '';
      editor(
        context,
        id == null ? 'Add profile' : 'Rename profile',
        (_, _) => [field('Profile name', value, (v) => value = v, length: 32)],
        () async => update(profiles.named(value, id: id)),
      );
    }

    Future<void> select(String id) async {
      if (switching || id == profiles.active) return;
      if (ref.read(syncProvider).busy) {
        throw const FormatException('Wait for sync to finish.');
      }
      setState(() => switching = true);
      var reschedule = false;
      try {
        // A locked or damaged secondary file must not strand the user on restart.
        final target = AppDatabase.local(id);
        try {
          await target.select(target.preferences).getSingle();
        } catch (_) {
          throw const FormatException(
            'Could not open that profile. Your current ledger is still active.',
          );
        } finally {
          await target.close();
        }
        if (!mounted) return;
        final alerts = ref.read(alertsProvider);
        final accent = ref.read(displayProvider).accent.banner;
        await alerts.initialized;
        if (!mounted) return;
        reschedule = true;
        await alerts.plugin.cancelAll();
        await DisplayPreferences.channel.invokeMethod<void>('summary', {
          'accent': accent,
        });
        await update(profiles.select(id));
      } catch (_) {
        // Reconcile all device side effects if saving the new selection failed.
        if (mounted && reschedule) {
          ref.invalidate(alertsProvider);
          ref.invalidate(reminderStoreProvider);
          ref.invalidate(expenseReminderMonitor);
          ref.invalidate(alertMonitor);
          ref.invalidate(summaryWidgetMonitor);
        }
        rethrow;
      } finally {
        if (mounted) {
          setState(() => switching = false);
        }
      }
    }

    return PopScope(
      canPop: !switching,
      child: Scaffold(
        appBar: AppBar(title: const Text('Local profiles')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Text(
                'Each profile has a separate ledger and backup. Anyone who unlocks Spendwise can switch profiles. Appearance and app lock are shared.',
              ),
              const SizedBox(height: 12),
              const Text(
                'Switching replaces scheduled reminders with those of the active profile.',
              ),
              const SizedBox(height: 16),
              if (switching) const LinearProgressIndicator(),
              for (final pair in profiles.names.entries)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  enabled: !switching,
                  title: Text(pair.value),
                  leading: Icon(
                    pair.key == profiles.active
                        ? Icons.check_circle
                        : Icons.person_outline,
                  ),
                  trailing: IconButton(
                    tooltip: 'Rename profile',
                    onPressed: switching ? null : () => name(pair.key),
                    icon: const Icon(Icons.edit_outlined),
                  ),
                  onTap: () => attempt(context, () => select(pair.key)),
                ),
              FilledButton.icon(
                onPressed: switching ? null : () => name(),
                icon: const Icon(Icons.add),
                label: const Text('Add profile'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
