import '../utils/safe_map.dart';

class Wallet {
  final int id;
  final int userId;
  final double balance;
  final List<WalletTransaction> transactions;

  Wallet({
    required this.id,
    required this.userId,
    required this.balance,
    required this.transactions,
  });

  factory Wallet.fromJson(Map<String, dynamic> j) => Wallet(
        id: j['id'] as int,
        userId: j['user_id'] as int,
        balance: (j['balance'] ?? 0).toDouble(),
        transactions: (j['transactions'] as List<dynamic>? ?? [])
            .map((t) => WalletTransaction.fromJson(safeMap(t)))
            .toList(),
      );
}

class WalletTransaction {
  final int id;
  final int walletId;
  final String type; // 'credit' | 'debit'
  final double amount;
  final String? reference;
  final String? description;
  final DateTime createdAt;

  WalletTransaction({
    required this.id,
    required this.walletId,
    required this.type,
    required this.amount,
    required this.createdAt,
    this.reference,
    this.description,
  });

  factory WalletTransaction.fromJson(Map<String, dynamic> j) => WalletTransaction(
        id: j['id'] as int,
        walletId: j['wallet_id'] as int,
        type: (j['type'] ?? 'credit') as String,
        amount: (j['amount'] ?? 0).toDouble(),
        reference: j['reference'] as String?,
        description: j['description'] as String?,
        createdAt: DateTime.tryParse(j['created_at']?.toString() ?? '') ?? DateTime.now(),
      );
}
