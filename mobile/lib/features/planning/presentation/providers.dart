import '../../ledger/presentation/providers.dart';
import '../../settings/presentation/providers.dart' show databaseProvider;
import '../data/alerts.dart';
import 'finance.dart';
import '../domain/wealth.dart';
import '../data/local_plans.dart';
import '../domain/plans.dart';
export '../domain/plans.dart';

final plansProvider = Provider<Plans>(
  (ref) => LocalPlans(ref.watch(databaseProvider)),
);
final goalsProvider = FutureProvider.autoDispose
    .family<List<SavingsGoal>, Book>(
      (ref, b) => ref.watch(plansProvider).goals(b),
      retry: (_, _) => null,
    );
final alertsProvider = Provider((ref) => Alerts());
final budgetsProvider = StreamProvider.autoDispose
    .family<List<PlanBudget>, Book>(
      (ref, b) => ref.watch(plansProvider).budgets(b),
    );
final rulesProvider = StreamProvider.autoDispose.family<List<Rule>, Book>(
  (ref, b) => ref.watch(plansProvider).rules(b),
);

final alertMonitor = FutureProvider.autoDispose<void>((ref) async {
  final b = ref.watch(bookProvider(null)).value;
  if (b == null) return;
  final budgets = ref.watch(budgetsProvider(b)).value;
  final rules = ref.watch(rulesProvider(b)).value;
  final cycles = ref.watch(itemsProvider((b, 'cycle'))).value;
  final store = ref.watch(plansProvider);
  final alerts = ref.watch(alertsProvider);
  for (final row in cycles ?? <Item>[]) {
    final cycle = CardCycle.read(row.data);
    if (cycle.remind) {
      await alerts.card(b, cycle);
    }
  }
  for (final budget in budgets ?? <PlanBudget>[]) {
    if (budget.reached.isNotEmpty) {
      await store.notify(budget, (n) => alerts.threshold(budget.id, n));
    }
  }
  for (final rule in rules ?? <Rule>[]) {
    if (rule.reminder) await alerts.schedule(b, rule);
  }
}, retry: (_, _) => null);
