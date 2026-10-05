import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:core/models/menu_item.dart';
import 'package:core/models/item_schema.dart';
import 'package:core/models/order_quote.dart';
import 'package:core/models/merchant_order.dart';
import 'package:core/utils/money.dart';
import 'package:core/utils/option_availability.dart';

void main() {
  group('Money formatting', () {
    test('formatNaira formats currency with symbol and thousands separator', () {
      expect(formatNaira(12500), '₦12,500');
      expect(formatNaira(0), '₦0');
      expect(formatNaira(7500.5, showDecimals: true), '₦7,500.50');
    });
  });

  group('Shared Fixture & Models Round-trip', () {
    late Map<String, dynamic> fixture;
    late Map<String, dynamic> fashionJson;
    late Map<String, dynamic> foodJson;

    setUp(() {
      final file = File('test/fixtures/menu_item_fashion.json');
      fixture = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      fashionJson = fixture['fashion_item'] as Map<String, dynamic>;
      foodJson = fixture['food_item'] as Map<String, dynamic>;
    });

    test('MenuItem.fromJson and toJson round-trip for fashion item with variants', () {
      final item = MenuItem.fromJson(fashionJson);

      expect(item.id, 12);
      expect(item.merchantId, 4);
      expect(item.name, 'Classic Tee');
      expect(item.price, 8000.0);
      expect(item.category, 'Tops');
      expect(item.hasOptions, true);
      expect(item.hasRequiredOptions, true);
      expect(item.fromPrice, 7500.0);
      expect(item.trackStock, true);
      expect(item.optionGroups.length, 3);
      expect(item.variants.length, 6);
      expect(item.metadata?['attributes']?['brand'], 'Kora');

      final serialized = item.toJson();
      expect(serialized['id'], 12);
      expect(serialized['has_options'], true);
      expect(serialized['has_required_options'], true);
      expect(serialized['from_price'], 7500.0);
      expect(serialized['track_stock'], true);
      expect((serialized['option_groups'] as List).length, 3);
      expect((serialized['variants'] as List).length, 6);
      expect(serialized['metadata']['attributes']['brand'], 'Kora');

      // Test copyWith
      final updated = item.copyWith(name: 'Updated Classic Tee', fromPrice: 7000.0);
      expect(updated.name, 'Updated Classic Tee');
      expect(updated.fromPrice, 7000.0);
      expect(updated.id, item.id);
      expect(updated.optionGroups.length, item.optionGroups.length);
    });

    test('MenuItem.fromJson and toJson for food item without variants', () {
      final item = MenuItem.fromJson(foodJson);

      expect(item.id, 200);
      expect(item.name, 'Jollof Rice');
      expect(item.hasOptions, false);
      expect(item.hasRequiredOptions, false);
      expect(item.trackStock, false);
      expect(item.optionGroups, isEmpty);
      expect(item.variants, isEmpty);
      expect(item.requiresPrep, true);
      expect(item.prepTimeMinutes, 20);

      final serialized = item.toJson();
      expect(serialized['id'], 200);
      expect(serialized['has_options'], false);
    });

    test('MerchantOrderItem optionsSummary computes summary string', () {
      final itemWithSummary = MerchantOrderItem(
        id: 1,
        name: 'Classic Tee',
        price: 7500.0,
        quantity: 2,
        notes: 'Gift wrap',
        selectedOptions: [
          {'option_id': 10, 'option_name': 'S'},
          {'option_id': 20, 'option_name': 'Navy'},
        ],
      );
      expect(itemWithSummary.optionsSummary, 'S · Navy');

      final plainItem = MerchantOrderItem(
        id: 2,
        name: 'Jollof Rice',
        price: 2500.0,
        quantity: 1,
      );
      expect(plainItem.optionsSummary, '');
    });

    test('ItemSchema parses category item schema correctly', () {
      final schemaJson = {
        'version': 1,
        'options_enabled': true,
        'variant_stock': 'required',
        'require_item_image': true,
        'require_prep_time': false,
        'prescription_flag': false,
        'limits': {
          'max_groups': 10,
          'max_values_per_group': 30,
          'max_axes': 3,
          'max_variants': 100,
        },
        'attributes': [
          {'key': 'brand', 'label': 'Brand', 'type': 'text', 'required': false},
          {
            'key': 'material',
            'label': 'Material',
            'type': 'select',
            'choices': ['Cotton', 'Polyester'],
            'required': false,
          },
        ],
        'option_templates': [
          {
            'key': 'size',
            'name': 'Size',
            'display_type': 'chips',
            'min_select': 1,
            'max_select': 1,
            'is_variant_axis': true,
            'requirement': 'required',
            'locked': true,
            'allow_custom_values': true,
            'values': [{'name': 'S'}, {'name': 'M'}],
          },
        ],
      };

      final schema = ItemSchema.fromJson(schemaJson);
      expect(schema.version, 1);
      expect(schema.optionsEnabled, true);
      expect(schema.variantStock, 'required');
      expect(schema.requireItemImage, true);
      expect(schema.attributes.length, 2);
      expect(schema.attributes[0].key, 'brand');
      expect(schema.attributes[1].choices, ['Cotton', 'Polyester']);
      expect(schema.optionTemplates.length, 1);
      expect(schema.optionTemplates[0].key, 'size');
      expect(schema.optionTemplates[0].values.length, 2);
    });

    test('OrderQuote parses quote response contract', () {
      final quoteJson = {
        'lines': [
          {
            'index': 0,
            'menu_item_id': 12,
            'merchant_id': 4,
            'name': 'Classic Tee',
            'quantity': 2,
            'unit_price': 8000.0,
            'line_total': 16000.0,
            'variant_id': 101,
            'selected_options': [
              {
                'group_id': 1,
                'group_name': 'Size',
                'option_id': 10,
                'option_name': 'S',
                'price_delta': 0.0,
              }
            ],
            'errors': [],
            'warnings': ['Only 2 left'],
          }
        ],
        'vendors': [
          {
            'merchant_id': 4,
            'name': 'Kora Styles',
            'is_open': true,
            'subtotal': 16000.0,
          }
        ],
        'delivery': {
          'available': true,
          'instant_fee': 1900.0,
          'shared_fee': 1200.0,
          'selected_type': 'instant',
          'delivery_fee': 1900.0,
        },
        'subtotal': 16000.0,
        'total': 17900.0,
        'requires_prescription': false,
        'can_place_order': true,
      };

      final quote = OrderQuote.fromJson(quoteJson);
      expect(quote.lines.length, 1);
      expect(quote.lines[0].unitPrice, 8000.0);
      expect(quote.lines[0].variantId, 101);
      expect(quote.lines[0].warnings, ['Only 2 left']);
      expect(quote.vendors.length, 1);
      expect(quote.vendors[0].name, 'Kora Styles');
      expect(quote.delivery.available, true);
      expect(quote.delivery.instantFee, 1900.0);
      expect(quote.delivery.sharedFee, 1200.0);
      expect(quote.subtotal, 16000.0);
      expect(quote.total, 17900.0);
      expect(quote.canPlaceOrder, true);
    });
  });

  group('OptionAvailability Rule against Shared Fixture Cases', () {
    late MenuItem item;
    late List<dynamic> testCases;

    setUp(() {
      final fixtureFile = File('test/fixtures/menu_item_fashion.json');
      final fixtureJson = jsonDecode(fixtureFile.readAsStringSync()) as Map<String, dynamic>;
      item = MenuItem.fromJson(fixtureJson['fashion_item'] as Map<String, dynamic>);

      final casesFile = File('test/fixtures/option_availability_cases.json');
      testCases = jsonDecode(casesFile.readAsStringSync()) as List<dynamic>;
    });

    test('OptionAvailability matches all expected cases in option_availability_cases.json', () {
      for (final tc in testCases) {
        final description = tc['description'] as String;
        final selectedIds = (tc['selection'] as List).map((e) => (e as num).toInt()).toSet();
        final expectedSelectable = tc['expected_selectable'] as Map<String, dynamic>;
        final expectedVariantId = tc['expected_variant_id'] as int?;

        for (final entry in expectedSelectable.entries) {
          final optionId = int.parse(entry.key);
          final expected = entry.value as bool;
          final actual = OptionAvailability.isSelectable(item, selectedIds, optionId);

          expect(
            actual,
            expected,
            reason: '$description: option $optionId expected selectable=$expected but was $actual',
          );
        }

        final resolvedVariant = OptionAvailability.variantFor(item, selectedIds);
        expect(
          resolvedVariant?.id,
          expectedVariantId,
          reason: '$description: expected variant $expectedVariantId but got ${resolvedVariant?.id}',
        );
      }
    });
  });
  group('MenuItem merchant payload fields', () {
    Map<String, dynamic> base() => {'id': 1, 'merchant_id': 2, 'name': 'Tee', 'price': 5000};

    test('the requires_acceptance column wins over a stale metadata copy', () {
      final item = MenuItem.fromJson({
        ...base(),
        'requires_acceptance': true,
        'metadata': {'requires_acceptance': false},
      });
      expect(item.requiresAcceptance, true);
    });

    test('a null requires_acceptance column means inherit, even if metadata says otherwise', () {
      final item = MenuItem.fromJson({
        ...base(),
        'requires_acceptance': null,
        'metadata': {'requires_acceptance': true},
      });
      expect(item.requiresAcceptance, isNull);
    });

    test('metadata is still used when the payload has no requires_acceptance key', () {
      final item = MenuItem.fromJson({
        ...base(),
        'metadata': {'requires_acceptance': true},
      });
      expect(item.requiresAcceptance, true);
    });

    test('stock_quantity and needs_attention_reasons parse and round-trip', () {
      final item = MenuItem.fromJson({
        ...base(),
        'track_stock': true,
        'stock_quantity': 12,
        'needs_attention': true,
        'needs_attention_reasons': ['Prep time is required'],
      });
      expect(item.stockQuantity, 12);
      expect(item.needsAttentionReasons, ['Prep time is required']);

      final again = MenuItem.fromJson(item.toJson());
      expect(again.stockQuantity, 12);
      expect(again.needsAttentionReasons, ['Prep time is required']);
    });

    test('the public payload has no stock_quantity', () {
      expect(MenuItem.fromJson(base()).stockQuantity, isNull);
    });
  });
}
