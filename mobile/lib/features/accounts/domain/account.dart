import 'package:spendwise/core/money.dart';

enum AccountType { cash, bank, savings, wallet, creditCard }

final class Account {
  const Account({
    required this.id,
    required this.name,
    required this.type,
    required this.openingBalance,
    this.archived = false,
    this.icon,
  });
  final String id, name;
  final String? icon;
  final AccountType type;
  final Money openingBalance;
  final bool archived;
}
