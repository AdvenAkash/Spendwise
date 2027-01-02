import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../settings/presentation/providers.dart';
import '../settings/presentation/profiles.dart' show profileList;
import 'backup.dart';

class PrivacyTile extends StatelessWidget {
  const PrivacyTile({super.key});
  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: const Icon(Icons.shield_outlined),
    title: const Text('Privacy & backup'),
    onTap: () => Navigator.of(
      context,
      rootNavigator: true,
    ).push(MaterialPageRoute<void>(builder: (_) => const _Privacy())),
  );
}

class _Privacy extends ConsumerStatefulWidget {
  const _Privacy();
  @override
  ConsumerState<_Privacy> createState() => _PrivacyState();
}

class _PrivacyState extends ConsumerState<_Privacy> {
  static const channel = MethodChannel('spendwise/privacy');
  Map<String, bool>? settings;
  bool busy = false;
  String? message;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final values = await channel.invokeMapMethod<String, bool>('settings');
      if (mounted) setState(() => settings = values);
    } catch (_) {
      if (mounted) setState(() => message = 'Could not read privacy settings.');
    }
  }

  Future<void> run(Future<void> Function() work) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await work();
    } catch (e) {
      message = e is FormatException && e.source == null
          ? e.message
          : 'Could not complete this operation. Check your file and device settings.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget toggle(String key, String label, String detail) => SwitchListTile(
    title: Text(label),
    subtitle: Text(detail),
    value: settings?[key] ?? false,
    onChanged: busy || settings == null
        ? null
        : (value) => run(() async {
            if (await channel.invokeMethod<bool>(key, value) == true) {
              await load();
            } else {
              message =
                  'Authentication cancelled or unavailable. Set up a device screen lock first.';
            }
          }),
  );
  Future<void> backup() async {
    final archive = await compute(
      seal,
      await snapshot(ref.read(databaseProvider)),
    );
    if (!mounted) return;
    final proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Save your recovery key'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Store this key in a password manager, separately from the backup. Each backup has a different key. Lost keys cannot be recovered.',
            ),
            const SizedBox(height: 16),
            SelectableText(
              archive.key,
              style: const TextStyle(fontFamily: 'monospace'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('I saved the key'),
          ),
        ],
      ),
    );
    if (proceed != true || !mounted) return;
    final saved = await FilePicker.saveFile(
      fileName: 'Spendwise-${DateTime.now().millisecondsSinceEpoch}.swbackup',
      bytes: archive.bytes,
      mimeType: 'application/octet-stream',
    );
    if (saved != null) message = 'Encrypted backup saved.';
  }

  Future<void> recover() async {
    final file = await FilePicker.pickFile(type: FileType.any);
    if (file == null || !mounted) return;
    if ((await file.length() ?? maxBackupBytes + 1) > maxBackupBytes) {
      throw const FormatException('Backup exceeds 32 MB.');
    }
    if (!mounted) return;
    String key = '';
    final proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Enter recovery key'),
        content: TextField(
          obscureText: true,
          enableSuggestions: false,
          autocorrect: false,
          onChanged: (s) => key = s,
          decoration: const InputDecoration(labelText: 'Recovery key'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Preview'),
          ),
        ],
      ),
    );
    if (proceed != true || !mounted) return;
    final data = await compute(previewBackup, (await file.readAsBytes(), key));
    if (!mounted) return;
    final count = data['transactions']!
        .where((r) => r['deleted_at'] == null)
        .length;
    final profiles = ref.read(profileList);
    final name = profiles.names[profiles.active]!;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Restore this backup?'),
        content: Text(
          'Destination profile · $name\n\n${data["accounts"]!.length} accounts · $count transactions · ${data["budgets"]!.length} budgets · ${data["recurring_rules"]!.length} recurring rules.\n\nRestoring replaces default categories, preferences and reminder settings. Only empty, unlinked ledgers can be restored.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    await restore(ref.read(databaseProvider), data);
    if (mounted) {
      ref.invalidate(databaseProvider);
      message =
          'Restore complete. Review notification permissions on this device.';
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Privacy & backup')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (busy) const LinearProgressIndicator(),
          if (message != null)
            Semantics(liveRegion: true, child: Text(message!)),
          if (settings == null && message != null)
            TextButton(onPressed: load, child: const Text('Retry')),
          toggle(
            'lock',
            'App lock',
            'Unlock with biometrics or your device PIN, pattern or password when returning to Spendwise or after two minutes of inactivity.',
          ),
          toggle(
            'screens',
            'Block screenshots',
            'Also restrict screen recording. Recent app previews are protected automatically.',
          ),
          const Divider(),
          const Text(
            'The local ledger uses SQLCipher with a device key. App lock protects access to the screen. Backups use a separate recovery key.',
          ),
          ListTile(
            leading: const Icon(Icons.lock_outline),
            title: const Text('Create encrypted backup'),
            onTap: busy ? null : () => run(backup),
          ),
          ListTile(
            leading: const Icon(Icons.restore),
            title: const Text('Restore backup'),
            onTap: busy ? null : () => run(recover),
          ),
          Text(
            'Backups cover only ${ref.watch(profileList.select((p) => p.names[p.active]))}. They include ledger entries, preferences, plans, loans, investments, splits and receipts. Back up each profile separately. Sign-in credentials are excluded. Reports and CSV exports are unencrypted.',
          ),
          const Divider(),
          ExpansionTile(
            title: const Text('Privacy policy'),
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(privacyPolicy),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

const privacyPolicy =
    '''Spendwise stores your ledger on this device. No registration is required. It checks GitHub for app updates on launch or resume, at most daily after a successful check, and when you request it. GitHub receives connection information such as IP address, but no ledger data.

You choose where to save and share exports and backups. Protect your recovery keys and remove copies you no longer need. Notifications can appear on your lock screen. Android handles device authentication.

Cloud sync is available only in configured builds and sends financial records to the configured service when linked. Clearing app storage removes the local ledger and its device key. It does not remove exported files or server copies. Save a backup first. For questions use the AdvenAkash/Spendwise GitHub repository without posting financial details.''';
