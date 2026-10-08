import 'package:core/models/menu_item.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:passenger_app/widgets/item_details_sheet.dart';

/// Shaped like the public menu API: no raw stock_quantity, variants carry a resolved `price`,
/// and a sold-out combination arrives as is_available:false.
MenuItem _publicItem({int? itemStockLeft}) => MenuItem.fromJson({
      'id': 1,
      'merchant_id': 10,
      'name': 'Classic Tee',
      'price': 5000.0,
      'category': 'Tops',
      'is_available': true,
      'has_options': true,
      'track_stock': true,
      'low_stock': true,
      'stock_left': itemStockLeft,
      'from_price': 5000.0,
      'option_groups': [
        {
          'id': 10,
          'name': 'Size',
          'min_select': 1,
          'max_select': 1,
          'is_variant_axis': true,
          'options': [
            {'id': 21, 'name': 'S', 'price_delta': 0.0, 'is_available': true},
            {'id': 22, 'name': 'M', 'price_delta': 1000.0, 'is_available': true},
          ],
        },
        {
          'id': 11,
          'name': 'Extras',
          'min_select': 0,
          'max_select': 1,
          'is_variant_axis': false,
          'options': [
            {'id': 40, 'name': 'Gift wrap', 'price_delta': 500.0, 'is_available': true},
          ],
        },
      ],
      'variants': [
        {'id': 7, 'option_ids': [21], 'price': 5000.0, 'is_available': false, 'low_stock': false, 'stock_left': 0},
        {'id': 8, 'option_ids': [22], 'price': 6000.0, 'is_available': true, 'low_stock': false, 'stock_left': null},
      ],
    });

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  void setLargeViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  Future<void> pumpSheet(WidgetTester tester, MenuItem item) async {
    setLargeViewport(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ItemDetailsSheet(item: item, merchantName: 'Kora Styles', onAdd: (_) {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a well-stocked variant is buyable even when another variant is sold out',
      (tester) async {
    // stock_left: 0 is what an older backend reported for the whole item whenever any single
    // variant was out; the sheet must not let that block a different, well-stocked variant.
    await pumpSheet(tester, _publicItem(itemStockLeft: 0));

    // M is the only sellable size, so it is preselected.
    expect(find.textContaining('Add to cart'), findsOneWidget);
    expect(find.text('Sold out'), findsNothing);
    // Nothing is low for this combination, so there is no misleading "Only N left".
    expect(find.textContaining('Only'), findsNothing);
  });

  testWidgets('the price shown is the variant price, which already includes the axis delta',
      (tester) async {
    await pumpSheet(tester, _publicItem());

    expect(find.text('Add to cart · ₦6,000'), findsOneWidget);

    // Add-ons are charged on top of the variant price.
    await tester.tap(find.textContaining('Gift wrap'));
    await tester.pumpAndSettle();
    expect(find.text('Add to cart · ₦6,500'), findsOneWidget);
  });

  testWidgets('a sold-out combination cannot be selected', (tester) async {
    await pumpSheet(tester, _publicItem());

    await tester.tap(find.text('S'));
    await tester.pumpAndSettle();

    // Tapping the sold-out S changes nothing: M stays the selection.
    expect(find.text('Add to cart · ₦6,000'), findsOneWidget);
  });
}
