import 'package:spendwise/core/money.dart';

enum EntryKind { income, expense, transfer }

final class LedgerEntry {
  LedgerEntry({
    required this.id,
    required this.accountId,
    required this.amount,
    required this.kind,
    required DateTime occurredAt,
    this.destinationId,
    this.categoryId,
    this.title = '',
    this.notes = '',
    this.method = '',
    this.tags = const [],
    this.version = 0,
  }) : occurredAt = occurredAt.toUtc() {
    if (amount.minor <= 0) throw ArgumentError('Amount must be positive');
    if ((kind == EntryKind.transfer) != (destinationId != null) ||
        destinationId == accountId ||
        (destinationId != null && categoryId != null)) {
      throw ArgumentError('Invalid transfer');
    }
    if (title.length > 100 ||
        notes.length > 1000 ||
        method.length > 40 ||
        tags.length > 12 ||
        tags.any((t) => t.trim().isEmpty || t.length > 32 || t.contains(','))) {
      throw const FormatException('Use up to 12 tags of 32 characters each.');
    }
  }
  final String id, accountId, title, notes, method;
  final List<String> tags;
  final String? destinationId, categoryId;
  final Money amount;
  final EntryKind kind;
  final DateTime occurredAt;
  final int version;
}
