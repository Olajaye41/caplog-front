import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:core/models/merchant_order.dart';
import 'package:merchant_app/providers/order_queue_provider.dart';
import 'package:merchant_app/screens/order_detail_screen.dart';
import 'package:merchant_app/widgets/incoming_order_popup.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  MerchantOrder buildTestOrder({
    required List<MerchantOrderItem> items,
  }) {
    return MerchantOrder(
      id: 200,
      merchantId: 1,
      merchantName: 'Test Boutique',
      status: MerchantOrderStatus.pending,
      items: items,
      subtotal: 15000,
      orderAmount: 15000,
      deliveryFee: 1500,
      total: 16500,
      deliveryAddress: '123 Test St, Calabar',
      createdAt: DateTime.now(),
      paymentStatus: 'paid',
    );
  }

  group('OrderDetailScreen displays options and notes', () {
    testWidgets('Displays 0 options without notes cleanly', (tester) async {
      final order = buildTestOrder(
        items: [
          MerchantOrderItem(
            id: 1,
            name: 'Plain Shirt',
            price: 5000,
            quantity: 1,
          ),
        ],
      );

      final provider = OrderQueueProvider('fake-token', 1);

      await tester.pumpWidget(
        ChangeNotifierProvider<OrderQueueProvider>.value(
          value: provider,
          child: MaterialApp(
            home: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const OrderDetailScreen(),
                      settings: RouteSettings(arguments: order),
                    ),
                  );
                },
                child: const Text('Open Order'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Order'));
      await tester.pumpAndSettle();

      expect(find.text('Plain Shirt'), findsOneWidget);
      expect(find.text('1x'), findsOneWidget);
      expect(find.byIcon(Icons.notes_rounded), findsNothing);
    });

    testWidgets('Displays 1 option with notes', (tester) async {
      final order = buildTestOrder(
        items: [
          MerchantOrderItem(
            id: 2,
            name: 'Designer Tee',
            price: 8000,
            quantity: 2,
            optionsSummary: 'Size: L',
            notes: 'Please wrap nicely',
          ),
        ],
      );

      final provider = OrderQueueProvider('fake-token', 1);

      await tester.pumpWidget(
        ChangeNotifierProvider<OrderQueueProvider>.value(
          value: provider,
          child: MaterialApp(
            home: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const OrderDetailScreen(),
                      settings: RouteSettings(arguments: order),
                    ),
                  );
                },
                child: const Text('Open Order'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Order'));
      await tester.pumpAndSettle();

      expect(find.text('Designer Tee'), findsOneWidget);
      expect(find.text('Size: L'), findsOneWidget);
      expect(find.text('Please wrap nicely'), findsOneWidget);
      expect(find.byIcon(Icons.notes_rounded), findsOneWidget);
    });

    testWidgets('Displays 3 options without notes', (tester) async {
      final order = buildTestOrder(
        items: [
          MerchantOrderItem(
            id: 3,
            name: 'Deluxe Combo',
            price: 12000,
            quantity: 1,
            selectedOptions: [
              {'option_name': 'Medium'},
              {'option_name': 'Red'},
              {'option_name': 'Beef'},
            ],
          ),
        ],
      );

      final provider = OrderQueueProvider('fake-token', 1);

      await tester.pumpWidget(
        ChangeNotifierProvider<OrderQueueProvider>.value(
          value: provider,
          child: MaterialApp(
            home: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const OrderDetailScreen(),
                      settings: RouteSettings(arguments: order),
                    ),
                  );
                },
                child: const Text('Open Order'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Order'));
      await tester.pumpAndSettle();

      expect(find.text('Deluxe Combo'), findsOneWidget);
      expect(find.text('Medium · Red · Beef'), findsOneWidget);
      expect(find.byIcon(Icons.notes_rounded), findsNothing);
    });
  });

  group('OrderQueueScreen and IncomingOrderPopup preview options', () {
    testWidgets('IncomingOrderPopup shows options in preview', (tester) async {
      final order = buildTestOrder(
        items: [
          MerchantOrderItem(
            id: 10,
            name: 'Linen Trousers',
            price: 7500,
            quantity: 1,
            optionsSummary: 'Navy · 32',
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: IncomingOrderPopup(
              order: order,
              onAccept: () {},
              onDecline: () {},
            ),
          ),
        ),
      );

      expect(find.text('1x '), findsOneWidget);
      expect(find.text('Linen Trousers (Navy · 32)'), findsOneWidget);
    });
  });
}
