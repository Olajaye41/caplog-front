class WalletTx {
  final int id;
  final String type; // 'credit' or 'debit'
  final double amount;
  final String currency;
  final String status;
  final DateTime createdAt;
  final String? description;

  WalletTx(
      {required this.id,
      required this.type,
      required this.amount,
      required this.currency,
      required this.status,
      required this.createdAt,
      this.description});

  factory WalletTx.fromJson(Map j) => WalletTx(
        id: j['id'],
        type: j['type'],
        amount: (j['amount'] as num).toDouble(),
        currency: j['currency'] ?? 'NGN',
        status: j['status'] ?? 'success',
        createdAt: DateTime.parse(j['created_at']),
        description: j['description']?.toString(),
      );
}

class Promo {
  final int id;
  final String code;
  final String description;
  final double? discountAmount;
  final double? discountPercent;
  final bool active;

  Promo(
      {required this.id,
      required this.code,
      required this.description,
      this.discountAmount,
      this.discountPercent,
      required this.active});

  factory Promo.fromJson(Map j) => Promo(
        id: j['id'],
        code: j['code'],
        description: j['description'] ?? '',
        discountAmount: j['discount_amount'] != null
            ? (j['discount_amount'] as num).toDouble()
            : null,
        discountPercent: j['discount_percent'] != null
            ? (j['discount_percent'] as num).toDouble()
            : null,
        active: j['active'] == true || j['active'] == 1,
      );
}

class SosContact {
  final int id;
  final String name;
  final String phone;
  SosContact({required this.id, required this.name, required this.phone});
  factory SosContact.fromJson(Map j) =>
      SosContact(id: j['id'], name: j['name'], phone: j['phone']);
}
