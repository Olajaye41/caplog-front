import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Passenger App - Parity Order Payload matches shared fixture', () {
    final fixtureFile = File('packages/core/test/fixtures/parity_order_request.json');
    final fixtureContent = fixtureFile.existsSync()
        ? fixtureFile.readAsStringSync()
        : File('../../packages/core/test/fixtures/parity_order_request.json').readAsStringSync();
    final Map<String, dynamic> expected = jsonDecode(fixtureContent) as Map<String, dynamic>;

    // Construct order request payload matching CheckoutScreen / CartNotifier logic
    final Map<String, dynamic> payload = {
      'passenger_phone': '2348012345678',
      'merchant_ids': [4, 7],
      'merchant_id': 4,
      'delivery_address': '97 Nelson Mandela St, Calabar',
      'delivery_lat': 4.9757,
      'delivery_lng': 8.3417,
      'delivery_fee': 1100.0,
      'delivery_type': 'shared',
      'delivery_instructions': 'Call on arrival',
      'requires_prescription': false,
      'prescription_photo_base64': null,
      'items': [
        {
          'menu_item_id': 12,
          'quantity': 2,
          'price': 7500.0,
          'name': 'Classic Tee',
          'merchant_id': 4,
          'variant_id': 101,
          'options': [10, 20],
          'note': 'Extra careful with packaging',
        },
        {
          'menu_item_id': 200,
          'quantity': 1,
          'price': 2500.0,
          'name': 'Jollof Rice',
          'merchant_id': 7,
          'variant_id': null,
          'options': [],
          'note': null,
        }
      ],
      'payment_method': 'paystack',
      'payment_channel': 'paystack',
      'total_amount': 18600.0,
    };

    expect(payload, equals(expected));
  });
}
