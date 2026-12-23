import '../../ledger/presentation/providers.dart';
import '../domain/report.dart';

final analyticsBookProvider = StreamProvider.autoDispose<Book>(
  (ref) => ref.watch(ledgerProvider).watch(null, includePostings: true),
  retry: (_, _) => null,
);

typedef Selection = ({
  Period period,
  DateTime today,
  DateTime? first,
  DateTime? last,
  Interval interval,
  String? account,
});
final reportProvider = Provider.autoDispose
    .family<Report, ({Book book, Selection selection})>((ref, args) {
      final s = args.selection;
      return Report.build(
        args.book,
        Window.resolve(s.period, s.today, first: s.first, last: s.last),
        s.interval,
        account: s.account,
      );
    });
