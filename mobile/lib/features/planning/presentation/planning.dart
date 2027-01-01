import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../core/widgets/surfaces.dart';
import '../../ledger/presentation/common.dart';
import '../../ledger/presentation/manage.dart';
import 'providers.dart';

void planning(BuildContext context, {DateTime? month, bool recurring = false}) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => Planning(month: month, recurring: recurring),
    ),
  );
}

class BudgetPreview extends ConsumerWidget {
  const BudgetPreview(this.book, {super.key});
  final Book book;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final budgets = ref.watch(budgetsProvider(book)).value ?? [];
    final overall =
        budgets.where((b) => b.category == null).firstOrNull ??
        budgets.firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            TextButton.icon(
              onPressed: () => planning(context, month: book.month),
              icon: const Icon(Icons.pie_chart_outline),
              label: const Text('Budgets'),
            ),
            TextButton.icon(
              onPressed: () => planning(context, recurring: true),
              icon: const Icon(Icons.event_repeat),
              label: const Text('Recurring'),
            ),
          ],
        ),
        if (overall != null)
          BudgetCard(book, overall, () => planning(context, month: book.month)),
      ],
    );
  }
}

class BudgetCard extends StatelessWidget {
  const BudgetCard(this.b, this.value, this.edit, {super.key});
  final Book b;
  final PlanBudget value;
  final VoidCallback edit;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = switch (value.status) {
      BudgetStatus.normal => theme.colorScheme.primary,
      BudgetStatus.warning => const Color(0xffd97706),
      BudgetStatus.exceeded => theme.colorScheme.error,
    };
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  value.category == null
                      ? 'Overall budget'
                      : b.category(value.category)?.name ?? 'Category',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: 'Manage budget',
                onPressed: edit,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          if (!b.hidden) ...[
            Text('${value.percent}% · ${value.status.name.toUpperCase()}'),
            const SizedBox(height: 10),
            LinearProgressIndicator(
              value: value.percent.toInt().clamp(0, 100) / 100,
              color: color,
              minHeight: 8,
              borderRadius: BorderRadius.circular(8),
            ),
            const SizedBox(height: 12),
            Text(
              '${b.format(value.spent)} spent of ${b.format(BigInt.from(value.limit))}',
            ),
            Text(
              '${b.format(value.remaining.abs())} ${value.remaining.isNegative ? 'over budget' : 'remaining'}',
              style: theme.textTheme.titleSmall,
            ),
          ] else
            const Text('Amounts hidden'),
        ],
      ),
    );
  }
}

class Planning extends ConsumerStatefulWidget {
  const Planning({super.key, this.month, this.recurring = false});
  final DateTime? month;
  final bool recurring;
  @override
  ConsumerState<Planning> createState() => _PlanningState();
}

class _PlanningState extends ConsumerState<Planning> {
  late DateTime? month = widget.month;
  void editBudget(Book b, [PlanBudget? old]) {
    var category = old?.category ?? '';
    var amount = old == null ? '' : decimal(BigInt.from(old.limit), b.currency);
    var thresholds = old?.thresholds.join(', ') ?? '';
    final store = ref.read(plansProvider);
    final alerts = ref.read(alertsProvider);
    editor(
      context,
      DateFormat.yMMMM(b.locale).format(b.month),
      (ctx, refresh) => [
        if (old == null)
          pick('Scope', category, {
            '': 'Overall budget',
            for (final c in b.categories)
              if (!c.archived && c.kind == CategoryKind.expense) c.id: c.name,
          }, (v) => refresh(() => category = v))
        else
          Text(b.category(old.category)?.name ?? 'Overall budget'),
        field(
          'Budget (${b.currency.code})',
          amount,
          (v) => amount = v,
          amount: true,
        ),
        field(
          'Alert percentages',
          thresholds,
          (v) => thresholds = v,
          length: 400,
        ),
        const Text('For example, 80, 100. Leave blank for no notifications.'),
      ],
      () async {
        final limit = minor(amount, b.currency);
        if (limit <= 0) throw const FormatException('Enter a positive amount.');
        final levels = parseThresholds(thresholds);
        if (levels.isNotEmpty) await alerts.allow();
        await store.budget(
          b,
          category.isEmpty ? null : category,
          limit,
          levels,
          id: old?.id,
        );
      },
    );
  }

  void ruleEditor(Book b, [Rule? old]) {
    final accounts = {
      for (final a in b.accounts)
        if (!a.archived) a.id: a.name,
    };
    if (accounts.isEmpty) {
      editAccount(context, ref.read(ledgerProvider), b);
      return;
    }
    var account = accounts.containsKey(old?.account)
        ? old!.account
        : accounts.keys.first;
    var kind = old?.kind ?? EntryKind.expense;
    String? category = old?.category;
    var frequency = old?.frequency ?? Frequency.monthly;
    var amount = old == null
        ? ''
        : decimal(BigInt.from(old.amount), b.currency);
    var due = old?.due ?? today(b);
    var end = old?.end;
    var reminder = old?.reminder ?? false;
    var lead = old?.leadDays ?? 0;
    var subscription = old?.subscription ?? false;
    var label = old?.label ?? '';
    final store = ref.read(plansProvider);
    final alerts = ref.read(alertsProvider);
    editor(
      context,
      old == null ? 'New recurring entry' : 'Edit recurring entry',
      (ctx, refresh) {
        final categories = {
          for (final c in b.categories)
            if (!c.archived && c.kind.name == kind.name) c.id: c.name,
        };
        if (!categories.containsKey(category)) category = null;
        Widget date(
          String title,
          DateTime? d,
          ValueChanged<DateTime> change,
        ) => OutlinedButton(
          onPressed: () async {
            final initial = d ?? due;
            final value = await showDatePicker(
              context: ctx,
              firstDate: DateTime(1900),
              lastDate: DateTime(2200, 12, 31),
              initialDate: DateTime(initial.year, initial.month, initial.day),
            );
            if (value != null && ctx.mounted) {
              refresh(() => change(calendar(isoDay(value))));
            }
          },
          child: Text(
            '$title · ${d == null ? 'None' : DateFormat.yMMMd(b.locale).format(d)}',
          ),
        );
        return [
          field(
            'Amount (${b.currency.code})',
            amount,
            (v) => amount = v,
            amount: true,
          ),
          pick('Type', kind, {
            EntryKind.expense: 'Expense',
            EntryKind.income: 'Income',
          }, (v) => refresh(() => kind = v)),
          pick('Account', account, accounts, (v) => refresh(() => account = v)),
          pick(
            'Category',
            category,
            categories,
            (v) => refresh(() => category = v),
          ),
          pick('Repeat', frequency, {
            for (final f in Frequency.values)
              f: toBeginningOfSentenceCase(f.name),
          }, (v) => refresh(() => frequency = v)),
          field('Name (optional)', label, (v) => label = v),
          if (kind == EntryKind.expense)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Track as subscription'),
              value: subscription,
              onChanged: (v) => refresh(() => subscription = v),
            ),
          date('Next due', due, (v) => due = v),
          date('End date', end, (v) => end = v),
          if (end != null)
            TextButton(
              onPressed: () => refresh(() => end = null),
              child: const Text('Remove end date'),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: reminder,
            onChanged: (v) => refresh(() => reminder = v),
            title: const Text('Remind me at 9 am'),
            subtitle: Text(
              'Due day if advance notice has passed · ${b.zone.name}',
            ),
          ),
          if (reminder)
            pick('Reminder', lead, {
              0: 'On due date',
              1: '1 day before',
              3: '3 days before',
              7: '7 days before',
            }, (v) => refresh(() => lead = v)),
          const Text(
            'You’ll confirm each occurrence before it is added to your ledger.',
          ),
        ];
      },
      () async {
        final n = minor(amount, b.currency);
        if (category == null || n <= 0 || end?.isBefore(due) == true) {
          throw const FormatException(
            'Check the amount, category and end date.',
          );
        }
        if (reminder) await alerts.allow();
        final rule = Rule(
          id: old?.id ?? '',
          account: account,
          category: category!,
          kind: kind,
          amount: n,
          frequency: frequency,
          start: old?.due == due ? old!.start : due,
          due: due,
          end: end,
          active: old?.active ?? true,
          reminder: reminder,
          label: label.trim(),
          subscription: kind == EntryKind.expense && subscription,
          leadDays: lead,
        );
        await store.saveRule(b, rule);
        if (old?.reminder == true && !reminder) await alerts.schedule(b, rule);
      },
    );
  }

  Widget ruleTile(Book b, Rule r) {
    final store = ref.read(plansProvider);
    final due = !r.due.isAfter(today(b));
    final label = r.finished
        ? 'Completed'
        : !r.active
        ? 'Paused'
        : due
        ? 'Due'
        : 'Upcoming';
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              badge(b.category(r.category)),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  r.label.isNotEmpty
                      ? r.label
                      : b.category(r.category)?.name ?? 'Category',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: 'Edit rule',
                onPressed: () => ruleEditor(b, r),
                icon: const Icon(Icons.edit_outlined),
              ),
            ],
          ),
          Text(
            '${b.accountName(r.account)} · ${r.kind.name} · ${b.format(BigInt.from(r.amount))}',
          ),
          Text(
            '${r.frequency.name} · $label${r.finished ? '' : ' · ${DateFormat.yMMMd(b.locale).format(r.due)}'}',
          ),
          if (!r.finished)
            Wrap(
              spacing: 8,
              children: [
                if (r.active && due)
                  FilledButton(
                    onPressed: () =>
                        attempt(context, () => store.confirm(b, r)),
                    child: const Text('Confirm & record'),
                  ),
                TextButton(
                  onPressed: () =>
                      attempt(context, () => store.pause(r, r.active)),
                  child: Text(r.active ? 'Pause' : 'Resume'),
                ),
              ],
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = bookProvider(month);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.recurring ? 'Recurring' : 'Monthly budgets'),
      ),
      body: SafeArea(
        child: result(ref.watch(p), (b) {
          final budgets = budgetsProvider(b), rules = rulesProvider(b);
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (ref.watch(alertMonitor).hasError)
                const Text(
                  'Notification delivery failed. Check Android permissions.',
                ),
              if (!widget.recurring)
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Previous month',
                      onPressed: () => setState(
                        () => month = DateTime(b.month.year, b.month.month - 1),
                      ),
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Expanded(
                      child: Text(
                        DateFormat.yMMMM(b.locale).format(b.month),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Next month',
                      onPressed: () => setState(
                        () => month = DateTime(b.month.year, b.month.month + 1),
                      ),
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
              FilledButton.icon(
                onPressed: () =>
                    widget.recurring ? ruleEditor(b) : editBudget(b),
                icon: const Icon(Icons.add),
                label: Text(
                  widget.recurring
                      ? b.accounts.any((a) => !a.archived)
                            ? 'Add rule'
                            : 'Add account'
                      : 'Add budget',
                ),
              ),
              const SizedBox(height: 16),
              if (widget.recurring)
                result(
                  ref.watch(rules),
                  (rows) => rows.isEmpty
                      ? const EmptyPanel(
                          Icons.event_repeat,
                          'No recurring entries',
                          'Plan income and payments, then confirm them when due.',
                        )
                      : Column(
                          children: [
                            for (final r in rows)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: ruleTile(b, r),
                              ),
                          ],
                        ),
                  () => ref.invalidate(rules),
                )
              else
                result(
                  ref.watch(budgets),
                  (rows) => rows.isEmpty
                      ? const EmptyPanel(
                          Icons.pie_chart_outline,
                          'No budgets this month',
                          'Set an overall limit or pick an expense category.',
                        )
                      : Column(
                          children: [
                            for (final budget in rows)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: BudgetCard(
                                  b,
                                  budget,
                                  () => editBudget(b, budget),
                                ),
                              ),
                          ],
                        ),
                  () => ref.invalidate(budgets),
                ),
            ],
          );
        }, () => ref.invalidate(p)),
      ),
    );
  }
}
