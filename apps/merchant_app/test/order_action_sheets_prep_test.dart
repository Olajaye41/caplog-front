import 'package:core/models/merchant_order.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:merchant_app/providers/order_queue_provider.dart';
import 'package:merchant_app/widgets/order_action_sheets.dart';
import 'package:provider/provider.dart';

class _MockOrderQueueProvider extends OrderQueueProvider {
  _MockOrderQueueProvider() : super('mock-token', 1);

  int? lastConfirmedOrderId;
  int? lastConfirmedPrepMinutes;

  @override
  Future<void> confirmOrder(int orderId, int prepMinutes) async {
    lastConfirmedOrderId = orderId;
    lastConfirmedPrepMinutes = prepMinutes;
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets('showOrderConfirmPrepSheet allows confirming with 0 mins ready immediately',
      (tester) async {
    final mockProvider = _MockOrderQueueProvider();

    final order = MerchantOrder.fromJson({
      'id': 99,
      'merchant_id': 1,
      'status': 'pending',
      'subtotal': 1200,
      'total': 1500,
      'created_at': '2026-09-14T12:00:00Z',
      'payment_status': 'paid',
      'items': [
        {
          'id': 1,
          'name': 'Cold Soda',
          'price': 400,
          'quantity': 3,
          'item_snapshot': {
            'requires_prep': false,
            'prep_time_minutes': 0,
          },
        },
      ],
    });

    await tester.pumpWidget(
      ChangeNotifierProvider<OrderQueueProvider>.value(
        value: mockProvider,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => showOrderConfirmPrepSheet(ctx, order),
                child: const Text('Open Sheet'),
              ),
            ),
          ),
        ),
      ),
    );

    // Tap button to open bottom sheet
    await tester.tap(find.text('Open Sheet'));
    await tester.pumpAndSettle();

    // Verify sheet contents
    expect(find.text('Ready Immediately (0 mins)'), findsOneWidget);
    expect(find.text('Recommended'), findsOneWidget);

    // Tap Ready Immediately
    await tester.tap(find.text('Ready Immediately (0 mins)'));
    await tester.pumpAndSettle();

    // Verify confirmed with 0 mins
    expect(mockProvider.lastConfirmedOrderId, 99);
    expect(mockProvider.lastConfirmedPrepMinutes, 0);
  });

  testWidgets('showOrderConfirmPrepSheet allows confirming with preset time buttons (15 mins, 30 mins)',
      (tester) async {
    final mockProvider = _MockOrderQueueProvider();

    final order = MerchantOrder.fromJson({
      'id': 101,
      'merchant_id': 1,
      'status': 'pending',
      'subtotal': 2000,
      'total': 2500,
      'created_at': '2026-09-14T12:00:00Z',
      'payment_status': 'paid',
      'items': [
        {
          'id': 1,
          'name': 'Fried Rice',
          'price': 2000,
          'quantity': 1,
          'item_snapshot': {
            'requires_prep': true,
            'prep_time_minutes': 15,
          },
        },
      ],
    });

    await tester.pumpWidget(
      ChangeNotifierProvider<OrderQueueProvider>.value(
        value: mockProvider,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => showOrderConfirmPrepSheet(ctx, order),
                child: const Text('Open Sheet'),
              ),
            ),
          ),
        ),
      ),
    );

    // Open sheet
    await tester.tap(find.text('Open Sheet'));
    await tester.pumpAndSettle();

    // Verify preset time buttons exist
    expect(find.text('15'), findsOneWidget);
    expect(find.text('30'), findsOneWidget);

    // Tap '15' mins preset button
    await tester.tap(find.text('15'));
    await tester.pumpAndSettle();

    expect(mockProvider.lastConfirmedOrderId, 101);
    expect(mockProvider.lastConfirmedPrepMinutes, 15);
  });
}
