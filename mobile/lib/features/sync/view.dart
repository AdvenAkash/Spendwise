import 'package:flutter/material.dart';

import 'package:intl/intl.dart';
import '../../core/widgets/surfaces.dart';

import '../ledger/presentation/providers.dart';
import 'controller.dart';
import 'client.dart';
import 'store.dart';

class SyncView extends ConsumerStatefulWidget {
  const SyncView({super.key});
  @override
  ConsumerState<SyncView> createState() => _SyncViewState();
}

class _SyncViewState extends ConsumerState<SyncView> {
  final form = GlobalKey<FormState>();
  final email = TextEditingController(),
      password = TextEditingController(),
      name = TextEditingController();
  bool register = false;
  @override
  void dispose() {
    email.dispose();
    password.dispose();
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(syncProvider);
    final theme = Theme.of(context);
    final linked = s.client.signedIn;
    final hidden = ref.watch(bookProvider(null)).value?.hidden ?? true;
    return Scaffold(
      appBar: AppBar(title: const Text('Cloud sync')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Icon(
                      linked ? Icons.cloud_done_outlined : Icons.cloud_outlined,
                      size: 34,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    linked
                        ? s.client.email!
                        : 'Your ledger stays on this device',
                    style: theme.textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    linked
                        ? '${s.pending} pending changes'
                        : 'Signing in uploads your accounts, categories, transactions, budgets and recurring rules. This ledger can only reconnect to the same cloud account.',
                  ),
                  if (linked && s.completed != null)
                    Text(
                      'Last check · ${DateFormat.yMMMd().add_jm().format(s.completed!)}',
                    ),
                  if (s.busy)
                    const Padding(
                      padding: EdgeInsets.only(top: 16),
                      child: LinearProgressIndicator(
                        semanticsLabel: 'Checking sync',
                      ),
                    ),
                  if (s.error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        s.error!,
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            if (!configured)
              const Text(
                'Cloud sync is unavailable in this build. You can keep using Spendwise offline.',
              )
            else if (!linked)
              Form(
                key: form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (register)
                      TextFormField(
                        controller: name,
                        decoration: const InputDecoration(labelText: 'Name'),
                        maxLength: 80,
                        validator: (v) =>
                            v!.trim().isEmpty ? 'Enter your name' : null,
                      ),
                    TextFormField(
                      controller: email,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(labelText: 'Email'),
                      validator: (v) =>
                          RegExp(
                            r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
                          ).hasMatch(v!.trim())
                          ? null
                          : 'Enter a valid email',
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: password,
                      obscureText: true,
                      enableSuggestions: false,
                      autocorrect: false,
                      decoration: const InputDecoration(
                        labelText: 'Password',
                        helperText: '12–128 characters',
                      ),
                      validator: (v) => v!.length < 12 || v.length > 128
                          ? 'Use 12–128 characters'
                          : null,
                    ),
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: s.busy
                          ? null
                          : () async {
                              if (!form.currentState!.validate()) return;
                              await s.run(
                                before: () => s.client.connect(
                                  email.text.trim(),
                                  password.text,
                                  register ? name.text.trim() : null,
                                ),
                              );
                              if (mounted) password.clear();
                            },
                      child: Text(
                        register
                            ? 'Create account and sync'
                            : 'Sign in and sync',
                      ),
                    ),
                    if (!s.bound)
                      TextButton(
                        onPressed: s.busy
                            ? null
                            : () => setState(() => register = !register),
                        child: Text(
                          register
                              ? 'Use existing account'
                              : 'Create a cloud account',
                        ),
                      ),
                  ],
                ),
              )
            else ...[
              FilledButton.icon(
                onPressed: s.busy ? null : () => s.run(),
                icon: const Icon(Icons.sync),
                label: const Text('Sync now'),
              ),
              TextButton(
                onPressed: s.busy
                    ? null
                    : () => s.run(before: s.client.disconnect),
                child: const Text('Sign out and keep local data'),
              ),
              if (s.issues.isNotEmpty)
                Text('Review changes', style: theme.textTheme.titleLarge),
              for (final issue in s.issues)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (issue['kind'] as String)
                              .replaceAll('_', ' ')
                              .toUpperCase(),
                          style: theme.textTheme.labelLarge,
                        ),
                        if (issue['reason'] != null) Text(issue['reason']),
                        if (issue['remote'] == null)
                          const Text(
                            'Edit this record on your device or retry after correcting its references.',
                          ),
                        _details('This device', issue['device'], hidden),
                        if (issue['remote'] != null)
                          _details(
                            'Cloud',
                            issue['remote']['operation'] == 'delete'
                                ? {}
                                : issue['remote']['payload'],
                            hidden,
                          ),
                        Wrap(
                          spacing: 8,
                          children: [
                            OutlinedButton(
                              onPressed: s.busy
                                  ? null
                                  : () => s.run(
                                      before: () => s.client.store.resolve(
                                        issue,
                                        cloud: false,
                                      ),
                                    ),
                              child: Text(
                                issue['remote'] == null
                                    ? 'Retry'
                                    : 'Keep device',
                              ),
                            ),
                            if (issue['remote'] != null)
                              FilledButton.tonal(
                                onPressed: s.busy
                                    ? null
                                    : () => s.run(
                                        before: () => s.client.store.resolve(
                                          issue,
                                          cloud: true,
                                        ),
                                      ),
                                child: const Text('Use cloud'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _details(String title, Json data, bool hidden) {
    final lines = <String>[];
    for (final entry in data.entries) {
      final k = entry.key;
      final v = entry.value;
      if (v == null ||
          v == '' ||
          [
            'created_at',
            'updated_at',
            'id',
            'version',
            'deleted_at',
            'currency',
          ].contains(k)) {
        continue;
      }
      var value = v.toString();
      if (k.endsWith('_minor')) {
        final currency = Currency.values.firstWhere(
          (c) => c.code == data['currency'],
        );
        value = hidden
            ? '••••'
            : '${currency.code} ${decimal(BigInt.from(v), currency)}';
      }
      lines.add("${k.replaceAll('_minor', '').replaceAll('_', ' ')} · $value");
    }
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Text(data.isEmpty ? '$title · Deleted' : title),
      children: [Text(lines.join('\n'))],
    );
  }
}
