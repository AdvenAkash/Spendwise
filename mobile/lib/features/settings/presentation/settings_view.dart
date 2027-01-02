import '../../security/privacy_view.dart';
import '../../updates/update_view.dart';
import '../../ledger/presentation/manage.dart';
import '../../ledger/presentation/providers.dart'
    show bookProvider, ledgerProvider;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spendwise/core/widgets/surfaces.dart';
import '../../planning/presentation/planning.dart';
import '../../reports/presentation/reports.dart';
import '../domain/settings.dart';
import 'providers.dart';
import 'reminders.dart';
import 'profiles.dart';
import '../../transactions/presentation/suggestions.dart';
import 'personalization.dart';

import 'package:go_router/go_router.dart';
import '../../sync/controller.dart';

class SettingsView extends ConsumerWidget {
  const SettingsView({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider).requireValue;
    final book = ref.watch(bookProvider(null)).value;
    final style = Theme.of(context).textTheme.titleMedium;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Appearance', style: style),
              const SizedBox(height: 8),
              RadioGroup<Appearance>(
                groupValue: settings.appearance,
                onChanged: (value) async {
                  if (value == null || value == settings.appearance) return;
                  try {
                    await ref.read(repositoryProvider).setAppearance(value);
                  } catch (_) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Could not save appearance. Try again.',
                          ),
                        ),
                      );
                    }
                  }
                },
                child: Column(
                  children: [
                    for (final item in [
                      (
                        Appearance.system,
                        'System',
                        Icons.brightness_auto_outlined,
                      ),
                      (Appearance.light, 'Light', Icons.light_mode_outlined),
                      (Appearance.dark, 'Dark', Icons.dark_mode_outlined),
                    ])
                      RadioListTile<Appearance>(
                        value: item.$1,
                        title: Text(item.$2),
                        secondary: Icon(item.$3),
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.trailing,
                      ),
                  ],
                ),
              ),
              const Divider(),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.palette_outlined),
                title: const Text('Personalize'),
                subtitle: const Text('Colours, home cards and feedback'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context, rootNavigator: true).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const PersonalizePage(),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.account_balance_wallet_outlined),
                title: const Text('Accounts'),
                onTap: () => manage(context),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.category_outlined),
                title: const Text('Categories'),
                onTap: () => manage(context, categories: true),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.pie_chart_outline),
                title: const Text('Budgets'),
                onTap: () => planning(context),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_repeat),
                title: const Text('Recurring'),
                onTap: () => planning(context, recurring: true),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.description_outlined),
                title: const Text('Reports & import'),
                onTap: () => reports(context),
              ),
              if (book != null) ReminderTile(book.zone),
              if (book != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.public),
                  title: const Text('Region & currency'),
                  subtitle: Text(book.zone.name),
                  onTap: () => region(context, ref.read(ledgerProvider), book),
                ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.cloud_outlined),
                title: const Text('Cloud sync'),
                subtitle: Text(
                  ref.watch(
                    syncProvider.select(
                      (s) => !s.client.signedIn
                          ? 'Optional · Off'
                          : s.issues.isNotEmpty
                          ? 'Review changes'
                          : s.error != null
                          ? 'Needs attention'
                          : 'Enabled',
                    ),
                  ),
                ),
                onTap: () => context.push('/sync'),
              ),
              const ProfilesTile(),
              const SuggestionsTile(),
              const PrivacyTile(),
              const UpdateTile(),
              const Divider(),
              Text('On this device', style: style),
              const SizedBox(height: 8),
              Text('Currency · ${settings.currency}'),
              Text('Locale · ${settings.locale}'),
              const SizedBox(height: 12),
              const Text(
                'Spendwise stores your data locally. No sign-in is needed.',
              ),
            ],
          ),
        ),
      ],
    );
  }
}
