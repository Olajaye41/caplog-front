import 'package:flutter_test/flutter_test.dart';
import 'package:merchant_app/main.dart';

void main() {
  test('merchant root widget is available', () {
    expect(const MerchantRoot(), isA<MerchantRoot>());
  });
}
