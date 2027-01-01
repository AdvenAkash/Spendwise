import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'providers.dart';
import '../../settings/presentation/personalization.dart';
export 'providers.dart';

const icons = {
  'food': Icons.restaurant,
  'cart': Icons.shopping_cart_outlined,
  'home': Icons.home_outlined,
  'bolt': Icons.bolt,
  'water': Icons.water_drop_outlined,
  'wifi': Icons.wifi,
  'phone': Icons.phone_android,
  'fuel': Icons.local_gas_station_outlined,
  'bus': Icons.directions_bus,
  'car': Icons.directions_car,
  'bag': Icons.shopping_bag_outlined,
  'movie': Icons.movie_outlined,
  'repeat': Icons.repeat,
  'health': Icons.health_and_safety_outlined,
  'school': Icons.school_outlined,
  'plane': Icons.flight,
  'bank': Icons.account_balance_outlined,
  'shield': Icons.shield_outlined,
  'family': Icons.people_outline,
  'gift': Icons.card_giftcard,
  'care': Icons.spa_outlined,
  'other': Icons.widgets_outlined,
  'work': Icons.work_outline,
  'laptop': Icons.laptop,
  'shop': Icons.storefront,
  'star': Icons.star_outline,
  'cash': Icons.payments_outlined,
  'growth': Icons.trending_up,
  'house': Icons.house_outlined,
  'plus': Icons.add,
};
const accountIcons = {
  'cash': Icons.payments_outlined,
  'bank': Icons.account_balance_outlined,
  'savings': Icons.savings_outlined,
  'wallet': Icons.account_balance_wallet_outlined,
  'creditCard': Icons.credit_card,
  'work': Icons.work_outline,
  'travel': Icons.flight,
  'home': Icons.house_outlined,
};
Widget accountBadge(Account a) => CircleAvatar(
  child: Icon(accountIcons[a.icon] ?? accountIcons[a.type.name]),
);
const accountNames = {
  AccountType.cash: 'Cash',
  AccountType.bank: 'Bank account',
  AccountType.savings: 'Savings account',
  AccountType.wallet: 'Digital wallet',
  AccountType.creditCard: 'Credit card',
};
const kinds = {
  EntryKind.expense: 'Expense',
  EntryKind.income: 'Income',
  EntryKind.transfer: 'Transfer',
};
Widget badge(Category? c) => CircleAvatar(
  backgroundColor: Color(c?.color ?? 0xff4f46e5),
  foregroundColor: Colors.white,
  child: Icon(icons[c?.icon] ?? Icons.swap_horiz, size: 20),
);
String errorText(Object e) => e is FormatException && e.source == null
    ? e.message
    : 'Could not save changes. Please try again.';
Future<void> attempt(BuildContext context, Future<void> Function() work) async {
  try {
    await work();
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(errorText(e))));
    }
  }
}

Widget result<T>(
  AsyncValue<T> state,
  Widget Function(T) builder,
  VoidCallback retry,
) => state.when(
  data: builder,
  loading: () => const Center(child: CircularProgressIndicator()),
  error: (_, _) => Center(
    child: TextButton(
      onPressed: retry,
      child: const Text('Could not load data. Retry'),
    ),
  ),
);
Widget field(
  String label,
  String value,
  ValueChanged<String> change, {
  bool amount = false,
  bool focus = false,
  Widget? suffix,
  Key? key,
  int length = 50,
}) => TextFormField(
  key: key,
  initialValue: value,
  autofocus: focus,
  onChanged: change,
  maxLength: length,
  keyboardType: amount
      ? const TextInputType.numberWithOptions(decimal: true, signed: true)
      : null,
  style: focus
      ? const TextStyle(fontSize: 30, fontWeight: FontWeight.w600)
      : null,
  decoration: InputDecoration(
    labelText: label,
    suffixIcon: suffix,
    counterText: '',
    border: const OutlineInputBorder(),
  ),
);
Widget pick<T>(
  String label,
  T? value,
  Map<T, String> items,
  ValueChanged<T> change,
) => Builder(
  key: ValueKey('picker:$label'),
  builder: (context) {
    final selected = items[value];
    final enabled = items.isNotEmpty;
    Future<void> open() async {
      FocusManager.instance.primaryFocus?.unfocus();
      final choice = await showModalBottomSheet<T>(
        context: context,
        useRootNavigator: true,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (_) => _Choices(label, value, items),
      );
      if (context.mounted && choice != null && choice != value) change(choice);
    }

    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      value: selected ?? 'Choose $label',
      onTap: enabled ? open : null,
      excludeSemantics: true,
      child: InkWell(
        onTap: enabled ? open : null,
        borderRadius: BorderRadius.circular(12),
        child: InputDecorator(
          isEmpty: selected == null,
          decoration: InputDecoration(
            enabled: enabled,
            labelText: label,
            suffixIcon: const Icon(Icons.expand_more_rounded),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
          child: Text(
            selected ?? '',
            style: Theme.of(context).textTheme.bodyLarge,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  },
);

class _Choices<T> extends StatefulWidget {
  const _Choices(this.label, this.value, this.items);
  final String label;
  final T? value;
  final Map<T, String> items;
  @override
  State<_Choices<T>> createState() => _ChoicesState<T>();
}

class _ChoicesState<T> extends State<_Choices<T>> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final entries = widget.items.entries
        .where((e) => e.value.toLowerCase().contains(query))
        .toList();
    final search = widget.items.length > 7;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: search ? MediaQuery.viewInsetsOf(context).bottom : 0,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .72,
          ),
          child: Column(
            mainAxisSize: search ? MainAxisSize.max : MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 8, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.label,
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              if (search)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                  child: TextField(
                    onChanged: (text) =>
                        setState(() => query = text.trim().toLowerCase()),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Search options',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
                  itemCount: entries.isEmpty ? 1 : entries.length,
                  itemBuilder: (context, i) {
                    if (entries.isEmpty) {
                      return const ListTile(title: Text('No matching options'));
                    }
                    final e = entries[i];
                    final selected = e.key == widget.value;
                    return ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      selected: selected,
                      selectedTileColor: colors.primaryContainer,
                      selectedColor: colors.onPrimaryContainer,
                      title: Text(e.value),
                      trailing: selected
                          ? const Icon(Icons.check_rounded)
                          : null,
                      onTap: () => Navigator.pop(context, e.key),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

int minor(String text, Currency currency) {
  try {
    return Money.parse(text.trim(), currency).minor;
  } on FormatException {
    throw FormatException(
      'Enter a valid ${currency.code} amount with up to ${currency.precision} decimal places.',
    );
  }
}

typedef Refresh = void Function(VoidCallback);

// Only this wrapper needs the keyboard's changing inset during IME animation.
class _KeyboardInset extends StatelessWidget {
  const _KeyboardInset({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: child,
  );
}

Future<bool?> editor(
  BuildContext context,
  String title,
  List<Widget> Function(BuildContext, Refresh) fields,
  Future<void> Function() submit, {
  String action = 'Save',
  bool fullHeight = false,
}) {
  String? error;
  bool busy = false;
  // Don't restore a focused history search and reopen the IME on dismissal.
  FocusManager.instance.primaryFocus?.unfocus();
  return showModalBottomSheet<bool>(
    context: context,
    // History lives in a nested navigator beneath the shell's floating button.
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, refresh) {
        Future<void> save() async {
          if (busy) return;
          refresh(() {
            busy = true;
            error = null;
          });
          try {
            await submit();
            if (ctx.mounted) {
              if (ProviderScope.containerOf(
                ctx,
                listen: false,
              ).read(displayProvider).has(DisplayOption.haptics)) {
                HapticFeedback.lightImpact();
              }
              Navigator.pop(ctx, true);
            }
          } catch (e) {
            if (ctx.mounted) {
              refresh(() {
                busy = false;
                error = errorText(e);
              });
            }
          }
        }

        return _KeyboardInset(
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: fullHeight ? MainAxisSize.max : MainAxisSize.min,
              children: [
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: RepaintBoundary(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(
                              title,
                              style: Theme.of(ctx).textTheme.titleLarge,
                            ),
                          ),
                          for (final child in fields(ctx, refresh))
                            Padding(
                              padding: const EdgeInsets.only(top: 16),
                              child: child,
                            ),
                          const SizedBox(height: 12),
                        ],
                      ),
                    ),
                  ),
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        error!,
                        style: TextStyle(
                          color: Theme.of(ctx).colorScheme.error,
                        ),
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  child: SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: FilledButton(
                      onPressed: busy ? null : save,
                      child: Text(busy ? 'Saving…' : action),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
