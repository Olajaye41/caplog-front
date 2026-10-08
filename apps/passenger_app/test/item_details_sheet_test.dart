import 'dart:convert';
import 'dart:io';
import 'package:core/models/cart_selection.dart';
import 'package:core/models/menu_item.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:passenger_app/widgets/item_details_sheet.dart';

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

  MenuItem loadFashionItem() {
    final fixtureFile = File('../../packages/core/test/fixtures/menu_item_fashion.json');
    final jsonString = fixtureFile.readAsStringSync();
    final data = jsonDecode(jsonString) as Map<String, dynamic>;
    return MenuItem.fromJson(Map<String, dynamic>.from(data['fashion_item'] as Map));
  }

  group('ItemDetailsSheet widget tests', () {
    testWidgets('requires required options before allowing add to cart', (tester) async {
      setLargeViewport(tester);
      final fashionItem = loadFashionItem();

      CartSelection? addedSelection;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ItemDetailsSheet(
              item: fashionItem,
              merchantName: 'Kora Styles',
              onAdd: (s) => addedSelection = s,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Header info check
      expect(find.text('Classic Tee'), findsOneWidget);
      expect(find.text('from ₦7,500'), findsOneWidget);

      // Attributes check
      expect(find.text('Brand: '), findsOneWidget);
      expect(find.text('Kora'), findsOneWidget);
      expect(find.text('Material: '), findsOneWidget);
      expect(find.text('Cotton'), findsOneWidget);

      // Button should say "Choose Size" or "Choose Colour" if both required and not selected
      expect(find.textContaining('Choose '), findsOneWidget);
      expect(addedSelection, isNull);

      // Select Size S
      await tester.tap(find.text('S'));
      await tester.pumpAndSettle();

      // Now should prompt to choose Colour
      expect(find.text('Choose Colour'), findsOneWidget);

      // Select Colour Navy
      await tester.tap(find.text('Navy'));
      await tester.pumpAndSettle();

      // Both Size (S) and Colour (Navy) selected!
      // Variant is S / Navy (price 7500, stock 2)
      expect(find.text('Add to cart · ₦7,500'), findsOneWidget);

      // Add to cart
      await tester.tap(find.text('Add to cart · ₦7,500'));
      await tester.pumpAndSettle();

      expect(addedSelection, isNotNull);
      expect(addedSelection!.optionIds, [10, 20]);
      expect(addedSelection!.unitPrice, 7500.0);
    });

    testWidgets('crosses out unavailable combinations and caps quantity to stock', (tester) async {
      setLargeViewport(tester);
      final fashionItem = loadFashionItem();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ItemDetailsSheet(
              item: fashionItem,
              merchantName: 'Kora Styles',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Select Navy first
      await tester.tap(find.text('Navy'));
      await tester.pumpAndSettle();

      // Variant [12, 20] (L, Navy) is unavailable (stock = 0).
      // Size 'L' ChoiceChip should not be selectable.
      // Now select S
      await tester.tap(find.text('S'));
      await tester.pumpAndSettle();

      // S / Navy has stock 2
      expect(find.text('Only 2 left'), findsOneWidget);

      // Quantity stepper: starts at 1
      expect(find.text('1'), findsOneWidget);

      // Tap '+'
      await tester.tap(find.byIcon(Icons.add_rounded));
      await tester.pumpAndSettle();
      expect(find.text('2'), findsOneWidget);

      // Tap '+' again: should stay at 2 because stock is capped at 2
      await tester.tap(find.byIcon(Icons.add_rounded));
      await tester.pumpAndSettle();
      expect(find.text('2'), findsOneWidget);
    });

    testWidgets('conflict handling clears incompatible axis option and shows hint', (tester) async {
      setLargeViewport(tester);
      final fashionItem = loadFashionItem();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ItemDetailsSheet(
              item: fashionItem,
              merchantName: 'Kora Styles',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Select M and Black (Variant [11, 21] is available, stock 8)
      await tester.tap(find.text('M'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Black'));
      await tester.pumpAndSettle();

      expect(find.text('Add to cart · ₦8,000'), findsOneWidget);

      // Now tap S. Variant [10, 21] (S, Black) is sold out / unavailable!
      // So selecting S should clear Black and show inline hint
      await tester.tap(find.text('S'));
      await tester.pumpAndSettle();

      expect(find.textContaining("Black isn't available with S"), findsOneWidget);
    });

    testWidgets('supports edit mode with initialSelection and Update item label', (tester) async {
      setLargeViewport(tester);
      final fashionItem = loadFashionItem();

      final initial = CartSelection(
        item: fashionItem,
        optionIds: [11, 20], // M, Navy
        selectedOptions: [
          {'group_id': 1, 'group_name': 'Size', 'option_id': 11, 'option_name': 'M', 'price_delta': 0.0},
          {'group_id': 2, 'group_name': 'Colour', 'option_id': 20, 'option_name': 'Navy', 'price_delta': 0.0},
        ],
        quantity: 2,
        note: 'Please wrap carefully',
        unitPrice: 8000.0,
      );

      CartSelection? updatedSelection;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ItemDetailsSheet(
              item: fashionItem,
              merchantName: 'Kora Styles',
              initialSelection: initial,
              onAdd: (s) => updatedSelection = s,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Note field should be pre-filled
      expect(find.text('Please wrap carefully'), findsOneWidget);
      // Quantity should be 2
      expect(find.text('2'), findsOneWidget);
      // Button should say Update item
      expect(find.text('Update item · ₦16,000'), findsOneWidget);

      await tester.tap(find.text('Update item · ₦16,000'));
      await tester.pumpAndSettle();

      expect(updatedSelection, isNotNull);
      expect(updatedSelection!.quantity, 2);
      expect(updatedSelection!.note, 'Please wrap carefully');
    });
  });
}
