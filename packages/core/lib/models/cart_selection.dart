import 'menu_item.dart';

class CartSelection {
  final MenuItem item;
  final List<int> optionIds;
  final List<Map<String, dynamic>> selectedOptions;
  final String? note;
  final int quantity;
  final double unitPrice;

  const CartSelection({
    required this.item,
    required this.optionIds,
    this.selectedOptions = const [],
    this.note,
    this.quantity = 1,
    required this.unitPrice,
  });

  String get lineKey {
    final sorted = List<int>.from(optionIds)..sort();
    final noteTrimmed = (note ?? '').trim();
    return '${item.id}|${sorted.join(",")}|$noteTrimmed';
  }

  String get optionsSummary {
    if (selectedOptions.isEmpty) return '';
    return selectedOptions
        .map((o) => o['option_name']?.toString() ?? o['name']?.toString() ?? '')
        .where((s) => s.isNotEmpty)
        .join(' · ');
  }

  Map<String, dynamic> toJson() => {
    'item': item.toJson(),
    'option_ids': optionIds,
    'selected_options': selectedOptions,
    'note': note,
    'quantity': quantity,
    'unit_price': unitPrice,
  };

  factory CartSelection.fromJson(Map<String, dynamic> j) => CartSelection(
    item: MenuItem.fromJson(Map<String, dynamic>.from(j['item'] as Map)),
    optionIds: (j['option_ids'] as List?)?.map((e) => (e as num).toInt()).toList() ?? const [],
    selectedOptions: (j['selected_options'] as List?)
            ?.map((e) => Map<String, dynamic>.from(e as Map))
            .toList() ??
        const [],
    note: j['note']?.toString(),
    quantity: (j['quantity'] as num?)?.toInt() ?? 1,
    unitPrice: (j['unit_price'] as num?)?.toDouble() ?? 0.0,
  );
}
