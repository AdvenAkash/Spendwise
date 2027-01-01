import 'package:intl/intl.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:spendwise/core/money.dart';
import '../../accounts/domain/account.dart';
import '../../categories/domain/category.dart';
import '../../transactions/domain/ledger_entry.dart';

export 'package:spendwise/core/money.dart';
export '../../accounts/domain/account.dart';
export '../../categories/domain/category.dart';
export '../../transactions/domain/ledger_entry.dart';

String decimal(BigInt minor, Currency c) {
  final p = c.precision;
  final digits = minor.abs().toString().padLeft(p + 1, '0');
  final split = digits.length - p;
  return '${minor.isNegative ? '-' : ''}${digits.substring(0, split)}${p == 0 ? '' : '.${digits.substring(split)}'}';
}

enum Ordering { newest, oldest, largest, smallest }

class HistoryQuery {
  const HistoryQuery({
    this.search = '',
    this.kind,
    this.account,
    this.category,
    this.tag = '',
    this.start,
    this.end,
    this.min,
    this.max,
    this.order = Ordering.newest,
    this.limit = 40,
  });
  final String search, tag;
  final String? account, category;
  final EntryKind? kind;
  final DateTime? start, end;
  final int? min, max;
  final Ordering order;
  final int limit;
}

typedef Posting = ({
  int timestamp,
  EntryKind kind,
  int minor,
  String source,
  String? destination,
  String? category,
});

String savingsRate(BigInt income, BigInt expense) => income == BigInt.zero
    ? 'N/A'
    : '${((income - expense) * BigInt.from(100)) ~/ income}%';

class Book {
  final postings = <Posting>[];
  Book(
    this.accounts,
    this.categories,
    this.currency,
    this.locale,
    this.zone,
    this.hidden,
    this.month,
  );
  final List<Account> accounts;
  final List<Category> categories;
  final Currency currency;
  final String locale;
  final tz.Location zone;
  final bool hidden;
  final DateTime month;
  final balances = <String, BigInt>{};
  final spending = <String, BigInt>{};
  final recentCategories = <EntryKind, String>{};
  final favourites = <String>{};
  String? recentAccount;
  BigInt income = BigInt.zero, expense = BigInt.zero;
  BigInt previousExpense = BigInt.zero;
  String get spendingComparison {
    if (hidden) return 'Spending hidden';
    final delta = expense - previousExpense;
    if (delta == BigInt.zero) return 'Spending unchanged from last month';
    return '${format(delta.abs())} ${delta.isNegative ? 'less' : 'more'} spent than the previous month';
  }

  BigInt get total => balances.values.fold(BigInt.zero, (a, b) => a + b);
  BigInt get savings => income - expense;
  String get rate => savingsRate(income, expense);
  tz.TZDateTime local(DateTime time) => tz.TZDateTime.from(time, zone);
  tz.TZDateTime date(
    int year,
    int month,
    int day, [
    int hour = 0,
    int minute = 0,
  ]) => tz.TZDateTime(zone, year, month, day, hour, minute);
  DateTime get start => date(month.year, month.month, 1);
  DateTime get end => date(month.year, month.month + 1, 1);
  String accountName(String? id) =>
      accounts.where((a) => a.id == id).firstOrNull?.name ?? 'Unknown';
  Category? category(String? id) =>
      categories.where((a) => a.id == id).firstOrNull;
  String format(BigInt value) {
    if (hidden) return '••••';
    final parts = decimal(value.abs(), currency).split('.');
    final digits = parts.first;
    final groups = <String>[];
    const width = 3;
    for (int i = digits.length; i > 0; i -= width) {
      final start = i - width;
      groups.insert(0, digits.substring(start < 0 ? 0 : start, i));
      if (start <= 0) break;
      if (locale == 'en-IN') {
        groups.insertAll(
          0,
          [
            for (var j = start; j > 0; j -= 2)
              digits.substring(j < 2 ? 0 : j - 2, j),
          ].reversed,
        );
        break;
      }
    }
    final symbol = NumberFormat.simpleCurrency(
      locale: locale,
      name: currency.code,
    ).currencySymbol;
    return '${value.isNegative ? '−' : ''}$symbol${groups.join(',')}${parts.length == 1 ? '' : '.${parts.last}'}';
  }

  void apply(
    String source,
    String? destination,
    String? category,
    EntryKind kind,
    int amount,
    bool inMonth,
  ) {
    applyTotal(
      source,
      destination,
      category,
      kind,
      BigInt.from(amount),
      inMonth,
    );
  }

  void applyTotal(
    String source,
    String? destination,
    String? category,
    EntryKind kind,
    BigInt n,
    bool inMonth,
  ) {
    balances[source] = balances[source]! + (kind == EntryKind.income ? n : -n);
    if (destination != null) balances[destination] = balances[destination]! + n;
    if (!inMonth) return;
    if (kind == EntryKind.income) income += n;
    if (kind == EntryKind.expense) {
      expense += n;
      final key = category ?? '';
      spending[key] = (spending[key] ?? BigInt.zero) + n;
    }
  }
}

typedef EntryTemplate = ({String id, String name, LedgerEntry entry});

abstract interface class Ledger {
  Future<void> favourite(String id, bool enabled);
  Future<void> saveTemplate(String name, LedgerEntry entry);
  Future<List<EntryTemplate>> templates();
  Future<void> removeTemplate(String id);
  Stream<Set<int>> activeDays(Book book, DateTime month);
  Stream<Book> watch(DateTime? month, {bool includePostings = false});
  Stream<List<LedgerEntry>> history(HistoryQuery query);
  Future<void> account(Account value);
  Future<void> category(Category value);
  Future<void> reorder(List<String> ids);
  Future<void> save(LedgerEntry entry);
  Future<void> deleted(String id, int version, bool deleted);
  Future<void> hide(bool value);
  Future<void> preferences(Currency currency, String locale, String zone);
}
