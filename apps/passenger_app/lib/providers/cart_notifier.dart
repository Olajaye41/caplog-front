import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:core/models/menu_item.dart';
import 'package:core/models/cart_selection.dart';

// ─── Cart Item ──────────────────────────────────────────────────
class CartItem {
  final MenuItem menuItem;
  final int quantity;
  final String merchantName;
  final List<int> optionIds;
  final List<Map<String, dynamic>> selectedOptions;
  final String? note;
  final double unitPrice;

  CartItem({
    required this.menuItem,
    required this.quantity,
    this.merchantName = '',
    this.optionIds = const [],
    this.selectedOptions = const [],
    this.note,
    double? unitPrice,
  }) : unitPrice = unitPrice ?? menuItem.price;

  String get lineKey {
    final sorted = List<int>.from(optionIds)..sort();
    final noteTrimmed = (note ?? '').trim();
    return '${menuItem.id}|${sorted.join(",")}|$noteTrimmed';
  }

  double get lineTotal => unitPrice * quantity;

  String get optionsSummary {
    if (selectedOptions.isEmpty) return '';
    return selectedOptions
        .map((o) => o['option_name']?.toString() ?? o['name']?.toString() ?? '')
        .where((s) => s.isNotEmpty)
        .join(' · ');
  }

  CartItem copyWith({
    MenuItem? menuItem,
    int? quantity,
    String? merchantName,
    List<int>? optionIds,
    List<Map<String, dynamic>>? selectedOptions,
    String? note,
    double? unitPrice,
  }) => CartItem(
    menuItem: menuItem ?? this.menuItem,
    quantity: quantity ?? this.quantity,
    merchantName: merchantName ?? this.merchantName,
    optionIds: optionIds ?? this.optionIds,
    selectedOptions: selectedOptions ?? this.selectedOptions,
    note: note ?? this.note,
    unitPrice: unitPrice ?? this.unitPrice,
  );

  Map<String, dynamic> toJson() => {
    'menu_item': menuItem.toJson(),
    'quantity': quantity,
    'merchant_name': merchantName,
    'option_ids': optionIds,
    'selected_options': selectedOptions,
    'note': note,
    'unit_price': unitPrice,
  };

  factory CartItem.fromJson(Map<String, dynamic> j) {
    MenuItem item;
    if (j.containsKey('menu_item') && j['menu_item'] is Map) {
      item = MenuItem.fromJson(Map<String, dynamic>.from(j['menu_item'] as Map));
    } else {
      // v2 fallback
      item = MenuItem(
        id: j['id'] is int ? j['id'] : (int.tryParse(j['id']?.toString() ?? '0') ?? 0),
        merchantId: j['merchant_id'] is int ? j['merchant_id'] : (int.tryParse(j['merchant_id']?.toString() ?? '0') ?? 0),
        name: j['name']?.toString() ?? '',
        price: (j['price'] as num?)?.toDouble() ?? 0.0,
        imageUrl: j['image_url']?.toString(),
        isAvailable: j['is_available'] == true,
        category: j['category']?.toString(),
        requiresPrep: j['requires_prep'] as bool?,
        prepTimeMinutes: (j['prep_time_minutes'] as num?)?.toInt(),
        metadata: j['metadata'] is Map ? Map<String, dynamic>.from(j['metadata'] as Map) : null,
      );
    }

    final rawIds = j['option_ids'];
    final idList = <int>[];
    if (rawIds is List) {
      for (final id in rawIds) {
        if (id is int) {
          idList.add(id);
        } else {
          final p = int.tryParse(id?.toString() ?? '');
          if (p != null) idList.add(p);
        }
      }
    }
    idList.sort();

    final rawOptions = j['selected_options'];
    final optionsList = <Map<String, dynamic>>[];
    if (rawOptions is List) {
      for (final o in rawOptions) {
        if (o is Map) optionsList.add(Map<String, dynamic>.from(o));
      }
    }

    return CartItem(
      menuItem: item,
      quantity: (j['quantity'] as num?)?.toInt() ?? 1,
      merchantName: j['merchant_name']?.toString() ?? '',
      optionIds: idList,
      selectedOptions: optionsList,
      note: j['note']?.toString(),
      unitPrice: (j['unit_price'] as num?)?.toDouble() ?? item.price,
    );
  }
}

// ─── Cart Notifier ──────────────────────────────────────────────
class CartNotifier extends ChangeNotifier {
  static const _prefKeyV3 = 'marketplace_cart_v3';
  static const _prefKeyV2 = 'marketplace_cart_v2';
  static const _ttlHours = 24;

  final Completer<void> _restoreCompleter = Completer<void>();

  // Track merchants in cart: merchantId -> merchantName
  final Map<int, String> _merchants = {};

  // lineKey → CartItem
  final Map<String, CartItem> _items = {};

  // ── Read ──────────────────────────────────────────────────────
  int? get merchantId => _merchants.keys.isNotEmpty ? _merchants.keys.first : null;
  String get merchantName => _merchants.values.isNotEmpty ? _merchants.values.first : '';
  Set<int> get merchantIds => Set.unmodifiable(_merchants.keys);
  Map<int, String> get merchants => Map.unmodifiable(_merchants);
  int get vendorCount => _merchants.length;
  bool get isMultiVendor => _merchants.length > 1;

  Map<String, CartItem> get items => Map.unmodifiable(_items);
  bool get isEmpty => _items.isEmpty;

  int get itemCount =>
      _items.values.fold(0, (sum, ci) => sum + ci.quantity);

  double get total =>
      _items.values.fold(0.0, (sum, ci) => sum + ci.lineTotal);

  int quantityOf(int itemId) => quantityOfItem(itemId);

  int quantityOfItem(int itemId) => _items.values
      .where((ci) => ci.menuItem.id == itemId)
      .fold(0, (sum, ci) => sum + ci.quantity);

  List<CartItem> linesForItem(int itemId) =>
      _items.values.where((ci) => ci.menuItem.id == itemId).toList();

  bool get requiresPrep => _items.values.any((ci) => ci.menuItem.requiresPrep);

  bool get requiresPrescription =>
      _items.values.any((ci) => ci.menuItem.requiresPrescription);

  int get maxPrepMinutes => _items.values.fold(0, (maxMins, ci) {
        final m = ci.menuItem.prepTimeMinutes;
        return m > maxMins ? m : maxMins;
      });

  bool get isRestored => _restoreCompleter.isCompleted;

  // ── Mutations ─────────────────────────────────────────────────
  void addSelection(CartSelection selection, String merchantName) {
    _merchants[selection.item.merchantId] = merchantName;
    final key = selection.lineKey;
    final existing = _items[key];
    if (existing != null) {
      _items[key] = existing.copyWith(
        quantity: existing.quantity + selection.quantity,
        merchantName: merchantName,
      );
    } else {
      _items[key] = CartItem(
        menuItem: selection.item,
        quantity: selection.quantity,
        merchantName: merchantName,
        optionIds: selection.optionIds,
        selectedOptions: selection.selectedOptions,
        note: selection.note,
        unitPrice: selection.unitPrice,
      );
    }
    _cleanupMerchants();
    _persist();
    notifyListeners();
  }

  void addItem(MenuItem item, String merchantName) {
    addSelection(
      CartSelection(
        item: item,
        optionIds: const [],
        selectedOptions: const [],
        quantity: 1,
        unitPrice: item.price,
      ),
      merchantName,
    );
  }

  void decrementLine(String lineKey) {
    final existing = _items[lineKey];
    if (existing == null) return;
    if (existing.quantity <= 1) {
      _items.remove(lineKey);
    } else {
      _items[lineKey] = existing.copyWith(quantity: existing.quantity - 1);
    }

    _cleanupMerchants();
    _persist();
    notifyListeners();
  }

  void updateLine(String oldLineKey, CartSelection newSelection) {
    final merchantName = _items[oldLineKey]?.merchantName ?? '';
    _items.remove(oldLineKey);

    final newKey = newSelection.lineKey;
    final existingAtNewKey = _items[newKey];
    if (existingAtNewKey != null) {
      _items[newKey] = existingAtNewKey.copyWith(
        quantity: existingAtNewKey.quantity + newSelection.quantity,
        merchantName: merchantName.isNotEmpty ? merchantName : existingAtNewKey.merchantName,
      );
    } else {
      _items[newKey] = CartItem(
        menuItem: newSelection.item,
        quantity: newSelection.quantity,
        merchantName: merchantName,
        optionIds: newSelection.optionIds,
        selectedOptions: newSelection.selectedOptions,
        note: newSelection.note,
        unitPrice: newSelection.unitPrice,
      );
    }

    _cleanupMerchants();
    _persist();
    notifyListeners();
  }

  void removeItem(int itemId) {
    _items.removeWhere((_, ci) => ci.menuItem.id == itemId);
    _cleanupMerchants();
    _persist();
    notifyListeners();
  }

  void removeItemLine(String lineKey) {
    _items.remove(lineKey);
    _cleanupMerchants();
    _persist();
    notifyListeners();
  }

  void _cleanupMerchants() {
    final activeMerchantIds = _items.values.map((ci) => ci.menuItem.merchantId).toSet();
    _merchants.removeWhere((id, _) => !activeMerchantIds.contains(id));
  }

  /// Pre-fill cart from a reorder validation result (valid items only).
  void preloadFromReorder(
    int merchantId,
    String merchantName,
    List<CartItem> validItems,
  ) {
    _items.clear();
    _merchants.clear();
    _merchants[merchantId] = merchantName;
    for (final ci in validItems) {
      _items[ci.lineKey] = ci.copyWith(merchantName: merchantName);
    }
    _persist();
    notifyListeners();
  }

  void clearCart() {
    _items.clear();
    _merchants.clear();
    _persist();
    notifyListeners();
  }

  // ── Persistence ───────────────────────────────────────────────
  Future<void> restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      var raw = prefs.getString(_prefKeyV3);
      bool isMigration = false;
      if (raw == null) {
        raw = prefs.getString(_prefKeyV2);
        isMigration = true;
      }

      if (raw != null) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        final savedAt = DateTime.tryParse(decoded['saved_at']?.toString() ?? '');
        if (savedAt != null && DateTime.now().difference(savedAt).inHours < _ttlHours) {
          if (decoded['merchants'] is Map) {
            (decoded['merchants'] as Map).forEach((k, v) {
              final id = int.tryParse(k.toString());
              if (id != null) _merchants[id] = v.toString();
            });
          } else if (decoded['merchant_id'] != null) {
            final mid = int.tryParse(decoded['merchant_id'].toString());
            if (mid != null) {
              _merchants[mid] = decoded['merchant_name']?.toString() ?? '';
            }
          }

          final itemsList = decoded['items'] as List<dynamic>? ?? [];
          for (final item in itemsList) {
            final ci = CartItem.fromJson(Map<String, dynamic>.from(item as Map));
            final existing = _items[ci.lineKey];
            if (existing != null) {
              _items[ci.lineKey] = existing.copyWith(
                quantity: existing.quantity + ci.quantity,
              );
            } else {
              _items[ci.lineKey] = ci;
            }
            if (ci.merchantName.isNotEmpty) {
              _merchants[ci.menuItem.merchantId] = ci.merchantName;
            }
          }

          if (isMigration) {
            await _persist();
            await prefs.remove(_prefKeyV2);
          }
        } else {
          await prefs.remove(_prefKeyV3);
          await prefs.remove(_prefKeyV2);
        }
      }

      _cleanupMerchants();
    } catch (e) {
      debugPrint('[CartNotifier] restore error: $e');
    } finally {
      if (!_restoreCompleter.isCompleted) {
        _restoreCompleter.complete();
      }
      notifyListeners();
    }
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_items.isEmpty) {
        await prefs.remove(_prefKeyV3);
        return;
      }
      final merchantsJson = <String, String>{};
      _merchants.forEach((k, v) => merchantsJson[k.toString()] = v);

      final payload = jsonEncode({
        'saved_at': DateTime.now().toIso8601String(),
        'merchant_id': merchantId,
        'merchant_name': merchantName,
        'merchants': merchantsJson,
        'items': _items.values.map((ci) => ci.toJson()).toList(),
      });
      await prefs.setString(_prefKeyV3, payload);
    } catch (e) {
      debugPrint('[CartNotifier] persist error: $e');
    }
  }
}
