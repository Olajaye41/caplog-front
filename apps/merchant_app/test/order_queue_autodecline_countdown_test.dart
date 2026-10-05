import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:core/theme.dart';
import 'package:core/models/merchant_order.dart';
import 'package:merchant_app/providers/order_queue_provider.dart';
import 'package:merchant_app/screens/order_queue_screen.dart';

void main() {
  MerchantOrder makeOrder({
    required int id,
    required MerchantOrderStatus status,
    required DateTime createdAt,
    bool requiresPrescription = false,
    String paymentStatus = 'paid',
  }) {
    return MerchantOrder(
      id: id,
      merchantId: 1,
      merchantName: 'Test Kitchen',
      status: status,
      paymentStatus: paymentStatus,
      items: [
        MerchantOrderItem(
          id: 1,
          name: 'Jollof Rice',
          price: 2500,
          quantity: 1,
        ),
      ],
      subtotal: 2500,
      orderAmount: 2500,
      deliveryFee: 500,
      total: 3000,
      deliveryAddress: '123 Test Street',
      createdAt: createdAt,
      requiresPrescription: requiresPrescription,
    );
  }

  testWidgets('OrderQueueScreen displays auto-decline countdown on incoming order', (tester) async {
    final now = DateTime.now();
    // 10 minute limit - 2 minutes 18 seconds elapsed = 7:42 remaining
    final order = makeOrder(
      id: 101,
      status: MerchantOrderStatus.pending,
      createdAt: now.subtract(const Duration(minutes: 2, seconds: 18)),
    );

    final provider = OrderQueueProvider('fake-token', 1);
    provider.setOrdersForTesting(pending: [order]);

    await tester.pumpWidget(
      ChangeNotifierProvider<OrderQueueProvider>.value(
        value: provider,
        child: const MaterialApp(
          home: Scaffold(
            body: OrderQueueScreen(),
          ),
        ),
      ),
    );
    await tester.pump();

    // Verify order card rendered
    expect(find.text('Order #101'), findsOneWidget);

    // Verify auto-declines countdown text
    expect(find.textContaining('Auto-declines in 7:'), findsOneWidget);
  });

  testWidgets('Prescription order uses 30 minute limit for countdown', (tester) async {
    final now = DateTime.now();
    // 30 minute limit - 2 minutes 18 seconds elapsed = 27:42 remaining
    final rxOrder = makeOrder(
      id: 102,
      status: MerchantOrderStatus.pending,
      createdAt: now.subtract(const Duration(minutes: 2, seconds: 18)),
      requiresPrescription: true,
    );

    final provider = OrderQueueProvider('fake-token', 1);
    provider.setOrdersForTesting(pending: [rxOrder]);

    await tester.pumpWidget(
      ChangeNotifierProvider<OrderQueueProvider>.value(
        value: provider,
        child: const MaterialApp(
          home: Scaffold(
            body: OrderQueueScreen(),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.textContaining('Auto-declines in 27:'), findsOneWidget);
  });

  testWidgets('Order under 3 minutes uses AppTheme.warning color', (tester) async {
    final now = DateTime.now();
    // 10 minute limit - 8 minutes elapsed = 2 minutes remaining (< 3m)
    final urgentOrder = makeOrder(
      id: 103,
      status: MerchantOrderStatus.pending,
      createdAt: now.subtract(const Duration(minutes: 8, seconds: 10)),
    );

    final provider = OrderQueueProvider('fake-token', 1);
    provider.setOrdersForTesting(pending: [urgentOrder]);

    await tester.pumpWidget(
      ChangeNotifierProvider<OrderQueueProvider>.value(
        value: provider,
        child: const MaterialApp(
          home: Scaffold(
            body: OrderQueueScreen(),
          ),
        ),
      ),
    );
    await tester.pump();

    final textWidget = tester.widget<Text>(find.textContaining('Auto-declines in 1:'));
    expect(textWidget.style?.color, equals(AppTheme.warning));
  });

  testWidgets('Preparing order does not display auto-decline countdown', (tester) async {
    final now = DateTime.now();
    final preparingOrder = makeOrder(
      id: 104,
      status: MerchantOrderStatus.preparing,
      createdAt: now.subtract(const Duration(minutes: 5)),
    );

    final provider = OrderQueueProvider('fake-token', 1);
    provider.setOrdersForTesting(preparing: [preparingOrder]);

    await tester.pumpWidget(
      ChangeNotifierProvider<OrderQueueProvider>.value(
        value: provider,
        child: const MaterialApp(
          home: Scaffold(
            body: OrderQueueScreen(),
          ),
        ),
      ),
    );
    await tester.pump();

    // Switch to Preparing tab
    await tester.tap(find.text('Preparing'));
    await tester.pumpAndSettle();

    expect(find.text('Order #104'), findsOneWidget);
    expect(find.textContaining('Auto-declines'), findsNothing);
  });

  testWidgets('Unpaid pending order does not display auto-decline countdown', (tester) async {
    final now = DateTime.now();
    final unpaidOrder = makeOrder(
      id: 105,
      status: MerchantOrderStatus.pending,
      createdAt: now.subtract(const Duration(minutes: 2)),
      paymentStatus: 'pending',
    );

    final provider = OrderQueueProvider('fake-token', 1);
    provider.setOrdersForTesting(pending: [unpaidOrder]);

    await tester.pumpWidget(
      ChangeNotifierProvider<OrderQueueProvider>.value(
        value: provider,
        child: const MaterialApp(
          home: Scaffold(
            body: OrderQueueScreen(),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Order #105'), findsOneWidget);
    expect(find.textContaining('Auto-declines'), findsNothing);
  });
}
