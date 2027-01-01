import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum Accent {
  indigo('Indigo', 0xff4f46e5, 0xffa5b4fc, 0xff37318d),
  teal('Teal', 0xff00695c, 0xff64dbc4, 0xff07554f),
  berry('Berry', 0xffa02e69, 0xffffa7cf, 0xff71224f),
  ocean('Ocean', 0xff125caf, 0xff91caff, 0xff144780);

  const Accent(this.label, this.light, this.dark, this.banner);
  final String label;
  final int light, dark, banner;
}

enum DisplayOption {
  black('AMOLED black'),
  motion('Animate amounts'),
  haptics('Haptic feedback'),
  widgetAmounts('Show amounts on Monthly Summary widget'),
  metrics('Cash flow and comparison'),
  accounts('Account balances'),
  recent('Recent activity'),
  budgets('Budgets and recurring'),
  spending('Top spending');

  const DisplayOption(this.label);
  final String label;
}

class DisplayPreferences {
  const DisplayPreferences({
    this.accent = Accent.indigo,
    this.options = const {
      DisplayOption.motion,
      DisplayOption.haptics,
      DisplayOption.metrics,
      DisplayOption.recent,
      DisplayOption.budgets,
      DisplayOption.spending,
    },
  });
  final Accent accent;
  final Set<DisplayOption> options;
  bool has(DisplayOption option) => options.contains(option);
  static const channel = MethodChannel('spendwise/display');
  static Future<DisplayPreferences> load() async {
    try {
      final keys = await channel.invokeListMethod<String>('read');
      if (keys != null && keys.contains('v1')) {
        return DisplayPreferences(
          accent: Accent.values.firstWhere(
            (a) => keys.contains(a.name),
            orElse: () => Accent.indigo,
          ),
          options: {
            for (final o in DisplayOption.values)
              if (keys.contains(o.name)) o,
          },
        );
      }
    } on PlatformException {
      return const DisplayPreferences();
    } on MissingPluginException {
      return const DisplayPreferences();
    }
    return const DisplayPreferences();
  }
}

final initialDisplay = Provider((ref) => const DisplayPreferences());
final displayProvider = NotifierProvider<DisplayController, DisplayPreferences>(
  DisplayController.new,
);

class DisplayController extends Notifier<DisplayPreferences> {
  @override
  DisplayPreferences build() => ref.watch(initialDisplay);
  Future<void> save(DisplayPreferences value) async {
    await DisplayPreferences.channel.invokeMethod<void>('save', [
      'v1',
      value.accent.name,
      for (final o in value.options) o.name,
    ]);
    state = value;
  }
}

class PersonalizePage extends ConsumerStatefulWidget {
  const PersonalizePage({super.key});
  @override
  ConsumerState<PersonalizePage> createState() => _PersonalizePageState();
}

class _PersonalizePageState extends ConsumerState<PersonalizePage> {
  late Accent accent = ref.read(displayProvider).accent;
  late Set<DisplayOption> options = {...ref.read(displayProvider).options};
  bool saving = false;
  Future<void> save() async {
    setState(() => saving = true);
    try {
      await ref
          .read(displayProvider.notifier)
          .save(
            DisplayPreferences(
              accent: accent,
              options: Set.unmodifiable(options),
            ),
          );
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      setState(() => saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save preferences. Try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(text, style: theme.textTheme.titleMedium),
    );
    Widget toggle(DisplayOption o, {String? detail}) => SwitchListTile.adaptive(
      contentPadding: EdgeInsets.zero,
      title: Text(o.label),
      subtitle: detail == null ? null : Text(detail),
      value: options.contains(o),
      onChanged: (on) => setState(() {
        if (on) {
          options.add(o);
        } else {
          options.remove(o);
        }
      }),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Personalize')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: AbsorbPointer(
              absorbing: saving,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(22, 0, 22, 36),
                children: [
                  heading('Accent colour'),
                  Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    children: [
                      for (final a in Accent.values)
                        ChoiceChip(
                          label: Text(a.label),
                          selected: a == accent,
                          showCheckmark: false,
                          avatar: CircleAvatar(
                            backgroundColor: Color(a.light),
                            child: a == accent
                                ? const Icon(
                                    Icons.check,
                                    size: 16,
                                    color: Colors.white,
                                  )
                                : null,
                          ),
                          onSelected: (_) => setState(() => accent = a),
                        ),
                    ],
                  ),
                  toggle(
                    DisplayOption.black,
                    detail: 'Use a pure black background in dark mode.',
                  ),
                  toggle(DisplayOption.motion),
                  toggle(
                    DisplayOption.haptics,
                    detail: 'Gentle feedback when saving entries.',
                  ),
                  const Divider(),
                  heading('Home cards'),
                  const Text('Monthly Summary always stays at the top.'),
                  for (final o in [
                    DisplayOption.metrics,
                    DisplayOption.accounts,
                    DisplayOption.recent,
                    DisplayOption.budgets,
                    DisplayOption.spending,
                  ])
                    toggle(o),
                  const Divider(),
                  heading('Android widgets'),
                  const Text(
                    'Long-press your Android home screen and choose Widgets → Spendwise. Add Today or Monthly Summary. Tap the widget to open Spendwise and refresh.',
                  ),
                  toggle(
                    DisplayOption.widgetAmounts,
                    detail:
                        'Shares monthly totals with your launcher where others can see them. App lock, screen protection or hidden amounts keep them masked.',
                  ),
                  const SizedBox(height: 20),
                  TextButton(
                    onPressed: () => setState(() {
                      const defaults = DisplayPreferences();
                      accent = defaults.accent;
                      options = {...defaults.options};
                    }),
                    child: const Text('Reset to defaults'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 8, 22, 12),
          child: FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 52),
              backgroundColor: Color(accent.light),
              foregroundColor: Colors.white,
            ),
            onPressed: saving ? null : save,
            child: Text(saving ? 'Saving…' : 'Save changes'),
          ),
        ),
      ),
    );
  }
}
