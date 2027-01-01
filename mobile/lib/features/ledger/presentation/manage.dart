import 'package:flutter/material.dart';
import '../../../core/database/defaults.dart';
import 'common.dart';

Future<bool?> editAccount(
  BuildContext context,
  Ledger ledger,
  Book b, [
  Account? old,
]) {
  var name = old?.name ?? '',
      amount = old == null
          ? ''
          : decimal(BigInt.from(old.openingBalance.minor), b.currency);
  var type = old?.type ?? AccountType.cash;
  String? icon = old?.icon;
  var archived = old?.archived ?? false;
  return editor(
    context,
    old == null ? 'Add account' : 'Edit account',
    (ctx, refresh) => [
      field('Account name', name, (v) => name = v),
      pick('Account type', type, accountNames, (v) => refresh(() => type = v)),
      field(
        'Opening balance (${b.currency.code})',
        amount,
        (v) => amount = v,
        amount: true,
      ),
      Text(
        type == AccountType.creditCard
            ? 'Enter outstanding debt as a negative balance. Record repayments as transfers.'
            : 'Leave blank to start at zero.',
      ),
      const Text('Account icon'),
      Wrap(
        children: [
          for (final entry in accountIcons.entries)
            IconButton.filledTonal(
              tooltip: entry.key == 'creditCard'
                  ? 'Card icon'
                  : '${entry.key} icon',
              isSelected:
                  (accountIcons.containsKey(icon) ? icon : type.name) ==
                  entry.key,
              onPressed: () => refresh(() => icon = entry.key),
              icon: Icon(entry.value),
            ),
        ],
      ),
      if (old != null)
        SwitchListTile(
          title: const Text('Archived'),
          subtitle: const Text(
            'Keep the balance and history, hide from new entries.',
          ),
          value: archived,
          onChanged: (v) => refresh(() => archived = v),
        ),
    ],
    () => ledger.account(
      Account(
        id: old?.id ?? '',
        name: name,
        type: type,
        icon: icon,
        openingBalance: Money(
          amount.trim().isEmpty ? 0 : minor(amount, b.currency),
          b.currency,
        ),
        archived: archived,
      ),
    ),
  );
}

Future<bool?> editCategory(
  BuildContext context,
  Ledger ledger, [
  Category? old,
]) {
  var name = old?.name ?? '', icon = old?.icon ?? 'food';
  var color = old?.color ?? tones.first;
  var kind = old?.kind ?? CategoryKind.expense;
  var archived = old?.archived ?? false;
  return editor(
    context,
    old == null ? 'Add category' : 'Edit category',
    (ctx, refresh) => [
      field('Category name', name, (v) => name = v),
      if (old == null)
        pick('Type', kind, {
          CategoryKind.expense: 'Expense',
          CategoryKind.income: 'Income',
        }, (v) => refresh(() => kind = v)),
      Wrap(
        children: [
          for (final e in icons.entries)
            IconButton.filledTonal(
              tooltip: e.key,
              isSelected: icon == e.key,
              onPressed: () => refresh(() => icon = e.key),
              icon: Icon(e.value),
            ),
        ],
      ),
      Wrap(
        children: [
          for (final c in tones)
            IconButton(
              tooltip: [
                'Indigo',
                'Green',
                'Rose',
                'Amber',
                'Blue',
                'Purple',
              ][tones.indexOf(c)],
              icon: CircleAvatar(
                radius: 16,
                backgroundColor: Color(c),
                child: color == c
                    ? const Icon(Icons.check, color: Colors.white)
                    : null,
              ),
              onPressed: () => refresh(() => color = c),
            ),
        ],
      ),
      if (old != null)
        SwitchListTile(
          title: const Text('Archived'),
          value: archived,
          onChanged: (v) => refresh(() => archived = v),
        ),
    ],
    () => ledger.category(
      Category(
        id: old?.id ?? '',
        name: name,
        kind: kind,
        icon: icon,
        color: color,
        archived: archived,
      ),
    ),
  );
}

void manage(BuildContext context, {bool categories = false}) {
  Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (context) => Consumer(
        builder: (context, ref, _) {
          final ledger = ref.watch(ledgerProvider);
          return Scaffold(
            appBar: AppBar(title: Text(categories ? 'Categories' : 'Accounts')),
            body: SafeArea(
              child: result(
                ref.watch(bookProvider(null)),
                (b) {
                  final ids = b.categories.map((c) => c.id).toList();
                  return ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      FilledButton.icon(
                        icon: const Icon(Icons.add),
                        onPressed: () => categories
                            ? editCategory(context, ledger)
                            : editAccount(context, ledger, b),
                        label: Text(
                          categories ? 'Add category' : 'Add account',
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (categories)
                        for (final (i, c) in b.categories.indexed)
                          ListTile(
                            leading: badge(c),
                            title: Text(c.name),
                            subtitle: Text(
                              '${c.kind.name}${c.archived ? ' · Archived' : ''}',
                            ),
                            onTap: () => editCategory(context, ledger, c),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (!c.archived || b.favourites.contains(c.id))
                                  IconButton(
                                    tooltip: b.favourites.contains(c.id)
                                        ? 'Unfavourite ${c.name}'
                                        : 'Favourite ${c.name}',
                                    icon: Icon(
                                      b.favourites.contains(c.id)
                                          ? Icons.star
                                          : Icons.star_border,
                                    ),
                                    onPressed: () => attempt(
                                      context,
                                      () => ledger.favourite(
                                        c.id,
                                        !b.favourites.contains(c.id),
                                      ),
                                    ),
                                  ),
                                if (i != 0)
                                  IconButton(
                                    tooltip: 'Move up',
                                    icon: const Icon(Icons.arrow_upward),
                                    onPressed: () => attempt(
                                      context,
                                      () => ledger.reorder(
                                        [...ids]
                                          ..removeAt(i)
                                          ..insert(i - 1, c.id),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          )
                      else
                        for (final a in b.accounts)
                          ListTile(
                            leading: accountBadge(a),
                            title: Text(a.name),
                            subtitle: Text(
                              '${accountNames[a.type]}${a.archived ? ' · Archived' : ''}\n${b.format(b.balances[a.id]!)}',
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => editAccount(context, ledger, b, a),
                          ),
                    ],
                  );
                },
                () => ref.invalidate(bookProvider(null)),
              ),
            ),
          );
        },
      ),
    ),
  );
}

void region(BuildContext context, Ledger ledger, Book b) {
  var currency = b.currency, locale = b.locale, zone = b.zone.name;
  editor(
    context,
    'Region & currency',
    (ctx, refresh) => [
      pick('Currency', currency, {
        for (final c in Currency.values) c: c.code,
      }, (v) => refresh(() => currency = v)),
      const Text(
        'Each currency has separate accounts and history. Switching preserves your data without conversion.',
      ),
      pick('Locale', locale, {
        for (final l in ['en-IN', 'en-US', 'en-GB']) l: l,
      }, (v) => refresh(() => locale = v)),
      pick('Time zone', zone, {
        for (final z in {
          zone,
          'Asia/Kolkata',
          'UTC',
          'America/New_York',
          'America/Los_Angeles',
          'Europe/London',
          'Asia/Tokyo',
          'Asia/Kuwait',
        })
          z: z,
      }, (v) => refresh(() => zone = v)),
    ],
    () => ledger.preferences(currency, locale, zone),
  );
}
