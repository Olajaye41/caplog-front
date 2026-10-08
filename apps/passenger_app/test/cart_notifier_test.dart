import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:core/models/menu_item.dart';
import 'package:core/models/cart_selection.dart';
import 'package:passenger_app/providers/cart_notifier.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CartNotifier QA Test Suite', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    final itemA1 = MenuItem(
      id: 101,
      merchantId: 1,
      name: 'Jollof Rice',
      description: 'Smoky party jollof',
      price: 2500,
      category: 'Mains',
      isAvailable: true,
    );

    final itemA2 = MenuItem(
      id: 102,
      merchantId: 1,
      name: 'Fried Chicken',
      description: 'Crispy fried chicken',
      price: 1500,
      category: 'Sides',
      isAvailable: true,
    );

    final itemB1 = MenuItem(
      id: 201,
      merchantId: 2,
      name: 'Pepper Soup',
      description: 'Spicy goat meat pepper soup',
      price: 3000,
      category: 'Soups',
      isAvailable: true,
    );

    final itemC1 = MenuItem(
      id: 301,
      merchantId: 3,
      name: 'Ice Cream',
      description: 'Vanilla scoop',
      price: 1200,
      category: 'Desserts',
      isAvailable: true,
    );

    test('Initial cart is completely empty', () {
      final cart = CartNotifier();
      expect(cart.isEmpty, isTrue);
      expect(cart.itemCount, equals(0));
      expect(cart.total, equals(0.0));
      expect(cart.merchantId, isNull);
      expect(cart.vendorCount, equals(0));
      expect(cart.isMultiVendor, isFalse);
    });

    test('Adding single item sets merchant and updates total', () {
      final cart = CartNotifier();
      cart.addItem(itemA1, 'FoodCo');

      expect(cart.isEmpty, isFalse);
      expect(cart.merchantId, equals(1));
      expect(cart.merchantName, equals('FoodCo'));
      expect(cart.vendorCount, equals(1));
      expect(cart.isMultiVendor, isFalse);
      expect(cart.itemCount, equals(1));
      expect(cart.total, equals(2500.0));
      expect(cart.quantityOf(101), equals(1));
    });

    test('Adding same item multiple times increases quantity', () {
      final cart = CartNotifier();
      cart.addItem(itemA1, 'FoodCo');
      cart.addItem(itemA1, 'FoodCo');
      cart.addItem(itemA1, 'FoodCo');

      expect(cart.itemCount, equals(3));
      expect(cart.total, equals(7500.0));
      expect(cart.quantityOf(101), equals(3));
    });

    test('Adding multiple distinct items from same merchant aggregates total', () {
      final cart = CartNotifier();
      cart.addItem(itemA1, 'FoodCo');
      cart.addItem(itemA2, 'FoodCo');

      expect(cart.itemCount, equals(2));
      expect(cart.items.length, equals(2));
      expect(cart.total, equals(4000.0));
      expect(cart.vendorCount, equals(1));
      expect(cart.isMultiVendor, isFalse);
    });

    test('Multi-vendor support allows items from multiple merchants in one cart', () {
      final cart = CartNotifier();
      cart.addItem(itemA1, 'FoodCo');
      cart.addItem(itemB1, 'MamaPut');
      cart.addItem(itemC1, 'SweetTreats');

      expect(cart.itemCount, equals(3));
      expect(cart.items.length, equals(3));
      expect(cart.total, equals(2500.0 + 3000.0 + 1200.0));
      expect(cart.vendorCount, equals(3));
      expect(cart.isMultiVendor, isTrue);
      expect(cart.merchantIds, containsAll([1, 2, 3]));
    });

    test('Removing item reduces quantity and updates vendor count', () {
      final cart = CartNotifier();
      cart.addItem(itemA1, 'FoodCo');
      cart.addItem(itemB1, 'MamaPut');
      expect(cart.vendorCount, equals(2));

      cart.removeItem(101);
      expect(cart.quantityOf(101), equals(0));
      expect(cart.vendorCount, equals(1));
      expect(cart.merchantIds, equals({2}));
      expect(cart.total, equals(3000.0));

      cart.removeItem(201);
      expect(cart.isEmpty, isTrue);
      expect(cart.vendorCount, equals(0));
    });

    test('preloadFromReorder pre-populates cart with reorder line items', () {
      final cart = CartNotifier();
      cart.preloadFromReorder(
        1,
        'FoodCo',
        [
          CartItem(menuItem: itemA1, quantity: 2),
          CartItem(menuItem: itemA2, quantity: 3),
        ],
      );

      expect(cart.merchantId, equals(1));
      expect(cart.merchantName, equals('FoodCo'));
      expect(cart.itemCount, equals(5));
      expect(cart.items.length, equals(2));
      expect(cart.total, equals(2 * 2500.0 + 3 * 1500.0));
    });

    test('Decrementing quantity reduces count before item removal', () {
      final cart = CartNotifier();
      cart.addItem(itemA1, 'FoodCo');
      cart.addItem(itemA1, 'FoodCo'); // Qty 2

      expect(cart.quantityOf(101), equals(2));
      expect(cart.total, equals(5000.0));

      final lineKey = cart.items.keys.first;
      cart.decrementLine(lineKey); // Qty drops to 1
      expect(cart.quantityOf(101), equals(1));
      expect(cart.total, equals(2500.0));
      expect(cart.isEmpty, isFalse);

      cart.decrementLine(lineKey); // Qty drops to 0, item removed
      expect(cart.quantityOf(101), equals(0));
      expect(cart.isEmpty, isTrue);
      expect(cart.total, equals(0.0));
    });

    test('Computes requiresPrep and maxPrepMinutes accurately', () {
      final cart = CartNotifier();
      final groceryItem = MenuItem(
        id: 501,
        merchantId: 10,
        name: 'Packaged Water',
        price: 300,
        isAvailable: true,
        requiresPrep: false,
        prepTimeMinutes: 0,
      );
      final cookedItem = MenuItem(
        id: 502,
        merchantId: 11,
        name: 'Grilled Fish',
        price: 4500,
        isAvailable: true,
        requiresPrep: true,
        prepTimeMinutes: 25,
      );

      cart.addItem(groceryItem, 'QuickMart');
      expect(cart.requiresPrep, isFalse);
      expect(cart.maxPrepMinutes, equals(0));

      cart.addItem(cookedItem, 'FishGrill');
      expect(cart.requiresPrep, isTrue);
      expect(cart.maxPrepMinutes, equals(25));
    });

    test('Different options create separate lines while same options and note merge', () {
      final cart = CartNotifier();

      // Line 1: S / Navy, no note
      final sel1 = CartSelection(
        item: itemA1,
        optionIds: [10, 20],
        selectedOptions: [
          {'group_id': 1, 'group_name': 'Size', 'option_id': 10, 'option_name': 'S'},
          {'group_id': 2, 'group_name': 'Colour', 'option_id': 20, 'option_name': 'Navy'},
        ],
        quantity: 1,
        unitPrice: 2500.0,
      );

      // Line 2: M / Navy, no note
      final sel2 = CartSelection(
        item: itemA1,
        optionIds: [11, 20],
        selectedOptions: [
          {'group_id': 1, 'group_name': 'Size', 'option_id': 11, 'option_name': 'M'},
          {'group_id': 2, 'group_name': 'Colour', 'option_id': 20, 'option_name': 'Navy'},
        ],
        quantity: 2,
        unitPrice: 2800.0,
      );

      cart.addSelection(sel1, 'FoodCo');
      cart.addSelection(sel2, 'FoodCo');

      // 2 distinct lines
      expect(cart.items.length, equals(2));
      // Sum quantity across lines
      expect(cart.quantityOfItem(101), equals(3));
      expect(cart.total, equals(1 * 2500.0 + 2 * 2800.0));

      // Adding sel1 again merges into line 1
      cart.addSelection(sel1, 'FoodCo');
      expect(cart.items.length, equals(2));
      expect(cart.quantityOfItem(101), equals(4));
    });

    test('updateLine updates line and merges into existing line if new key matches', () {
      final cart = CartNotifier();

      final sel1 = CartSelection(
        item: itemA1,
        optionIds: [10],
        quantity: 1,
        unitPrice: 2500.0,
      );
      final sel2 = CartSelection(
        item: itemA1,
        optionIds: [11],
        quantity: 2,
        unitPrice: 2600.0,
      );

      cart.addSelection(sel1, 'FoodCo');
      cart.addSelection(sel2, 'FoodCo');
      expect(cart.items.length, equals(2));

      // Update sel1 to have optionIds: [11] (matching sel2)
      final updatedSel1 = CartSelection(
        item: itemA1,
        optionIds: [11],
        quantity: 3,
        unitPrice: 2600.0,
      );

      cart.updateLine(sel1.lineKey, updatedSel1);

      // Now merged into 1 line with total quantity 5 (2 + 3)
      expect(cart.items.length, equals(1));
      expect(cart.quantityOfItem(101), equals(5));
    });

    test('Migrates v2 cart to v3 and preserves metadata & prescription requirements', () async {
      final v2Data = jsonEncode({
        'saved_at': DateTime.now().toIso8601String(),
        'merchant_id': 5,
        'merchant_name': 'HealthPlus',
        'items': [
          {
            'id': 777,
            'merchant_id': 5,
            'name': 'Amoxicillin 500mg',
            'price': 1800.0,
            'is_available': true,
            'quantity': 2,
            'merchant_name': 'HealthPlus',
            'metadata': {'requires_prescription': true, 'attributes': {'nafdac': 'A4-1234'}},
          }
        ],
      });

      SharedPreferences.setMockInitialValues({
        'marketplace_cart_v2': v2Data,
      });

      final cart = CartNotifier();
      await cart.restore();

      expect(cart.itemCount, equals(2));
      expect(cart.items.length, equals(1));
      expect(cart.requiresPrescription, isTrue);
      expect(cart.items.values.first.menuItem.metadata!['attributes']['nafdac'], equals('A4-1234'));

      // Verify v3 key was persisted and v2 key was removed
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('marketplace_cart_v3'), isNotNull);
      expect(prefs.getString('marketplace_cart_v2'), isNull);
    });

    test('Add before restore finishes is not lost', () async {
      SharedPreferences.setMockInitialValues({});
      final cart = CartNotifier();

      // Add item immediately without awaiting restore
      cart.addItem(itemA1, 'FoodCo');

      // Now await restore
      await cart.restore();

      expect(cart.itemCount, equals(1));
      expect(cart.quantityOfItem(101), equals(1));
    });
  });
}
