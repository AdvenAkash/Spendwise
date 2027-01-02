import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/database/cipher.dart' show ledgerVault;
import '../../../app/app.dart';
import '../../ledger/presentation/common.dart';
import '../../planning/presentation/providers.dart' show alertsProvider;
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
      final raw = await _storage.read(key: _key);
      final value = raw == null ? const Profiles() : Profiles.decode(raw);
      final prefs = await DisplayPreferences.load();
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
      try {
        final alerts = ref.read(alertsProvider);
        await alerts.initialized;
        await alerts.plugin.cancelAll();
        await const MethodChannel(
          'spendwise/payments',
        ).invokeMethod<void>('clear');
        await DisplayPreferences.channel.invokeMethod<void>('summary', {
          'accent': ref.read(displayProvider).accent.banner,
        });
        await update(profiles.select(id));
      } finally {
        if (mounted) {
          setState(() => switching = false);
        }
      }
    }

    return Scaffold(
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
              'Switching replaces scheduled reminders with those of the active profile and clears payment suggestions and source selections.',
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
    );
  }
}
