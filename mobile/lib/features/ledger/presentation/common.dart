import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'providers.dart';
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
  int length = 50,
}) => TextFormField(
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
    counterText: '',
    border: const OutlineInputBorder(),
  ),
);
Widget pick<T>(
  String label,
  T? value,
  Map<T, String> items,
  ValueChanged<T> change,
) => DropdownButtonFormField<T>(
  key: ValueKey((label, value)),
  initialValue: value,
  isExpanded: true,
  decoration: InputDecoration(
    labelText: label,
    border: const OutlineInputBorder(),
  ),
  items: [
    for (final e in items.entries)
      DropdownMenuItem(
        value: e.key,
        child: Text(e.value, overflow: TextOverflow.ellipsis),
      ),
  ],
  onChanged: (v) {
    if (v != null) change(v);
  },
);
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
              HapticFeedback.lightImpact();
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
