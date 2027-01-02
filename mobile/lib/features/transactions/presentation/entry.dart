import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../ledger/presentation/common.dart';
import '../../ledger/presentation/manage.dart';
import 'quick_entry.dart';
import 'extras.dart';

class NewEntry extends ConsumerWidget {
  const NewEntry({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final b = ref.watch(bookProvider(null)).value;
    if (b == null) return const SizedBox.shrink();
    final empty = !b.accounts.any((a) => !a.archived);
    return FloatingActionButton(
      tooltip: empty ? 'Create account' : 'New transaction',
      onPressed: () => editEntry(context, ref.read(ledgerProvider), b),
      child: const Icon(Icons.add),
    );
  }
}

Future<void> editEntry(
  BuildContext context,
  Ledger ledger,
  Book b, {
  LedgerEntry? entry,
  bool duplicate = false,
  LedgerEntry? suggestion,
  VoidCallback? onSaved,
}) async {
  final old = duplicate ? null : entry;
  entry ??= suggestion;
  final accounts = {
    for (final a in b.accounts)
      if (!a.archived || a.id == old?.accountId || a.id == old?.destinationId)
        a.id: a.name,
  };
  if (accounts.isEmpty) {
    await editAccount(context, ledger, b);
    return;
  }
  var source =
      [
        entry?.accountId,
        b.recentAccount,
      ].whereType<String>().where(accounts.containsKey).firstOrNull ??
      accounts.keys.first;
  var destination = entry?.destinationId;
  var kind = entry?.kind ?? EntryKind.expense;
  var category = entry?.categoryId ?? b.recentCategories[kind];
  var when = b.local(
    old?.occurredAt ?? suggestion?.occurredAt ?? DateTime.now(),
  );
  var amount = entry == null
      ? ''
      : decimal(BigInt.from(entry.amount.minor), b.currency);
  var title = entry?.title ?? '',
      notes = entry?.notes ?? '',
      method = entry?.method ?? '',
      tags = entry?.tags.join(', ') ?? '';
  bool all = false;
  int amountRevision = 0, detailsRevision = 0;
  await editor(
    context,
    old != null
        ? 'Edit transaction'
        : duplicate
        ? 'Duplicate transaction'
        : 'New transaction',
    (ctx, refresh) {
      final eligible = b.categories
          .where(
            (c) =>
                c.kind.name == kind.name &&
                (!c.archived || c.id == old?.categoryId),
          )
          .toList();
      final choices = [
        ...eligible.where((c) => b.favourites.contains(c.id)),
        ...eligible.where((c) => !b.favourites.contains(c.id)),
      ];
      if (!choices.any((c) => c.id == category)) category = null;
      final visible = all ? choices : choices.take(6).toList();
      if (category != null && !visible.any((c) => c.id == category)) {
        visible.insert(0, b.category(category)!);
      }
      final targets = {...accounts}..remove(source);
      if (!targets.containsKey(destination)) destination = null;
      return [
        field(
          'Amount (${b.currency.code})',
          amount,
          (v) => amount = v,
          amount: true,
          focus: true,
          length: 24,
          key: ValueKey(amountRevision),
          suffix: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Calculator',
                icon: const Icon(Icons.calculate_outlined),
                onPressed: () async {
                  FocusScope.of(ctx).unfocus();
                  final value = await calculator(ctx, amount, b.currency);
                  if (value != null && ctx.mounted) {
                    refresh(() {
                      amount = value;
                      amountRevision++;
                    });
                  }
                },
              ),
              if (entry == null)
                IconButton(
                  tooltip: 'Templates',
                  icon: const Icon(Icons.bookmarks_outlined),
                  onPressed: () => attempt(ctx, () async {
                    FocusScope.of(ctx).unfocus();
                    final draft = await chooseTemplate(ctx, ledger, b);
                    if (draft == null || !ctx.mounted) return;
                    refresh(() {
                      source = draft.accountId;
                      destination = draft.destinationId;
                      kind = draft.kind;
                      category = draft.categoryId;
                      amount = decimal(
                        BigInt.from(draft.amount.minor),
                        b.currency,
                      );
                      title = draft.title;
                      notes = draft.notes;
                      method = draft.method;
                      tags = draft.tags.join(', ');
                      when = b.local(DateTime.now());
                      all = false;
                      amountRevision++;
                      detailsRevision++;
                    });
                  }),
                ),
            ],
          ),
        ),
        pick(
          kind == EntryKind.transfer ? 'From' : 'Account',
          source,
          accounts,
          (v) => refresh(() => source = v),
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final k in kinds.entries)
              ChoiceChip(
                label: Text(k.value),
                selected: kind == k.key,
                showCheckmark: false,
                onSelected: (_) => refresh(() {
                  kind = k.key;
                  category = b.recentCategories[kind];
                  all = false;
                }),
              ),
          ],
        ),
        if (kind != EntryKind.transfer) ...[
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final c in visible)
                ChoiceChip(
                  avatar: badge(c),
                  label: Text(c.name),
                  selected: category == c.id,
                  showCheckmark: false,
                  onSelected: (_) => refresh(() => category = c.id),
                ),
              if (choices.length > 6)
                ActionChip(
                  label: Text(all ? 'Less' : 'All categories'),
                  onPressed: () => refresh(() => all = !all),
                ),
            ],
          ),
          if (choices.isEmpty)
            const Text('Create or restore a category in Settings first.'),
        ],
        if (kind == EntryKind.transfer)
          if (targets.isEmpty)
            const Text('Add a second account in Settings to transfer money.')
          else
            pick(
              'To',
              destination,
              targets,
              (v) => refresh(() => destination = v),
            ),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text(DateFormat.yMMMd(b.locale).format(when)),
              onPressed: () async {
                final day = await showDatePicker(
                  context: ctx,
                  initialDate: DateTime(when.year, when.month, when.day),
                  firstDate: DateTime(1900),
                  lastDate: DateTime(2200, 12, 31),
                );
                if (day != null && ctx.mounted) {
                  refresh(
                    () => when = b.date(
                      day.year,
                      day.month,
                      day.day,
                      when.hour,
                      when.minute,
                    ),
                  );
                }
              },
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.schedule),
              label: Text(DateFormat.jm(b.locale).format(when)),
              onPressed: () async {
                final time = await showTimePicker(
                  context: ctx,
                  initialTime: TimeOfDay(hour: when.hour, minute: when.minute),
                );
                if (time != null && ctx.mounted) {
                  refresh(
                    () => when = b.date(
                      when.year,
                      when.month,
                      when.day,
                      time.hour,
                      time.minute,
                    ),
                  );
                }
              },
            ),
          ],
        ),
        ExpansionTile(
          key: ValueKey('details-$detailsRevision'),
          title: const Text('More details'),
          maintainState: true,
          children: [
            field('Title', title, (v) => title = v, length: 100),
            const SizedBox(height: 12),
            field('Notes', notes, (v) => notes = v, length: 1000),
            const SizedBox(height: 12),
            field('Payment method', method, (v) => method = v, length: 40),
            const SizedBox(height: 12),
            field(
              'Tags, separated by commas',
              tags,
              (v) => tags = v,
              length: 408,
            ),
          ],
        ),
      ];
    },
    () async {
      final n = minor(amount, b.currency);
      if (n <= 0) {
        throw const FormatException('Enter an amount greater than zero.');
      }
      if (kind == EntryKind.transfer && destination == null) {
        throw const FormatException('Choose another account.');
      }
      if (kind != EntryKind.transfer && category == null) {
        throw const FormatException('Choose a category.');
      }
      await ledger.save(
        LedgerEntry(
          id: old?.id ?? '',
          version: old?.version ?? 0,
          accountId: source,
          amount: Money(n, b.currency),
          kind: kind,
          occurredAt: when,
          categoryId: kind == EntryKind.transfer ? null : category,
          destinationId: kind == EntryKind.transfer ? destination : null,
          title: title,
          notes: notes,
          method: method,
          tags: tags
              .split(',')
              .map((t) => t.trim())
              .where((t) => t.isNotEmpty)
              .toList(),
        ),
      );
      onSaved?.call();
    },
    fullHeight: true,
  );
}

class EntryTile extends ConsumerWidget {
  const EntryTile(this.b, this.e, {super.key, this.swipeActions = false});
  final bool swipeActions;
  final Book b;
  final LedgerEntry e;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = b.category(e.categoryId);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = switch (e.kind) {
      EntryKind.income => Color(dark ? 0xff22c55e : 0xff047857),
      EntryKind.expense => Color(dark ? 0xfff87171 : 0xffbe123c),
      EntryKind.transfer => Theme.of(context).colorScheme.onSurface,
    };
    final accounts =
        b.accountName(e.accountId) +
        (e.destinationId == null ? '' : ' → ${b.accountName(e.destinationId)}');
    final ledger = ref.read(ledgerProvider);
    void open() => editEntry(context, ledger, b, entry: e);
    Future<void> remove() async {
      final messenger = ScaffoldMessenger.of(context);
      await attempt(context, () async {
        await ledger.deleted(e.id, e.version, true);
        if (!messenger.mounted) return;
        messenger.clearSnackBars();
        messenger.showSnackBar(
          SnackBar(
            content: const Text('Transaction deleted'),
            action: SnackBarAction(
              label: 'Undo',
              onPressed: () async {
                try {
                  await ledger.deleted(e.id, e.version + 1, false);
                } catch (e) {
                  if (messenger.mounted) {
                    messenger.showSnackBar(
                      SnackBar(content: Text(errorText(e))),
                    );
                  }
                }
              },
            ),
          ),
        );
      });
    }

    Future<void> confirmRemove() async {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Delete transaction?'),
          content: Text(e.title.isEmpty ? c?.name ?? kinds[e.kind]! : e.title),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete'),
            ),
          ],
        ),
      );
      if (confirmed == true && context.mounted) await remove();
    }

    return Material(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 14, 0, 14),
          child: Row(
            children: [
              if (swipeActions)
                _SwipeBadge(
                  onEdit: open,
                  onDelete: confirmRemove,
                  child: badge(c),
                )
              else
                badge(c),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e.title.isEmpty ? c?.name ?? kinds[e.kind]! : e.title,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      '$accounts · ${DateFormat.MMMd(b.locale).add_jm().format(b.local(e.occurredAt))}',
                    ),
                    Text(
                      '${kinds[e.kind]}  ${b.format(BigInt.from(e.amount.minor))}',
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              _SwipeBadge(
                onEdit: open,
                onDelete: confirmRemove,
                enabled: swipeActions,
                child: PopupMenuButton<String>(
                  tooltip: 'Transaction actions',
                  itemBuilder: (_) => [
                    for (final label in [
                      'Edit',
                      'Duplicate',
                      'Save as template',
                      e.kind == EntryKind.expense
                          ? 'Split & receipt'
                          : 'Receipt',
                      'Delete',
                    ])
                      PopupMenuItem(value: label, child: Text(label)),
                  ],
                  onSelected: (action) async {
                    if (action == 'Split & receipt' || action == 'Receipt') {
                      await Navigator.of(context, rootNavigator: true).push(
                        MaterialPageRoute<void>(
                          builder: (_) => EntryExtras(b, e),
                        ),
                      );
                      return;
                    }
                    if (action == 'Save as template') {
                      await saveAsTemplate(context, ledger, e);
                      return;
                    }
                    if (action != 'Delete') {
                      await editEntry(
                        context,
                        ledger,
                        b,
                        entry: e,
                        duplicate: action == 'Duplicate',
                      );
                      return;
                    }
                    await remove();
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

// Reserve the icons for swipe actions. The body still switches tabs.
class _SwipeBadge extends StatefulWidget {
  const _SwipeBadge({
    required this.onEdit,
    required this.onDelete,
    required this.child,
    this.enabled = true,
  });
  final VoidCallback onEdit, onDelete;
  final Widget child;
  final bool enabled;
  @override
  State<_SwipeBadge> createState() => _SwipeBadgeState();
}

class _SwipeBadgeState extends State<_SwipeBadge> {
  double distance = 0;
  void clear() => setState(() => distance = 0);
  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onHorizontalDragStart: (_) => clear(),
      onHorizontalDragUpdate: (d) => setState(() => distance += d.delta.dx),
      onHorizontalDragCancel: clear,
      onHorizontalDragEnd: (_) {
        final dx = distance;
        clear();
        if (dx.abs() >= 48) (dx > 0 ? widget.onEdit : widget.onDelete)();
      },
      child: SizedBox.square(
        dimension: 48,
        child: Center(
          child: distance.abs() < 12
              ? widget.child
              : Icon(
                  distance > 0 ? Icons.edit_outlined : Icons.delete_outline,
                  size: distance.abs() >= 48 ? 28 : 20,
                  color: distance > 0
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.error,
                ),
        ),
      ),
    );
  }
}
