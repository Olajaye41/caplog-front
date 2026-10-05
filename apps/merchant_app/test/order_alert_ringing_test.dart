import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:core/models/merchant_order.dart';
import 'package:merchant_app/providers/order_queue_provider.dart';
import 'package:merchant_app/screens/order_queue_screen.dart';

void main() {
  MerchantOrder makeOrder(int id, {String paymentStatus = 'paid'}) {
    return MerchantOrder(
      id: id,
      merchantId: 1,
      merchantName: 'Test Store',
      status: MerchantOrderStatus.pending,
      paymentStatus: paymentStatus,
      items: [],
      subtotal: 1000,
      orderAmount: 1000,
      deliveryFee: 500,
      total: 1500,
      deliveryAddress: 'Test Address',
      createdAt: DateTime.now(),
    );
  }

  test('OrderQueueProvider ringing lifecycle: start on pending, stop on empty, mute behavior', () {
    int startCalls = 0;
    int stopCalls = 0;

    final provider = OrderQueueProvider(
      'token',
      1,
      null,
      () => startCalls++,
      () => stopCalls++,
    );

    expect(provider.isRinging, isFalse);
    expect(startCalls, 0);
    expect(stopCalls, 0);

    // 1. Refresh result going from 0 to 1 pending order -> start called once
    provider.setOrdersForTesting(pending: [makeOrder(101)]);
    expect(provider.isRinging, isTrue);
    expect(startCalls, 1);
    expect(stopCalls, 0);

    // Repeated update with same order -> no duplicate start call
    provider.setOrdersForTesting(pending: [makeOrder(101)]);
    expect(startCalls, 1);

    // 2. Going back to 0 -> stop called
    provider.setOrdersForTesting(pending: []);
    expect(provider.isRinging, isFalse);
    expect(stopCalls, 1);

    // 3. Pending order appears again -> rings
    provider.setOrdersForTesting(pending: [makeOrder(101)]);
    expect(provider.isRinging, isTrue);
    expect(startCalls, 2);

    // Mute -> stop called and isRinging is false
    provider.mute();
    expect(provider.isRinging, isFalse);
    expect(stopCalls, 2);

    // Same pending order again -> does NOT ring
    provider.setOrdersForTesting(pending: [makeOrder(101)]);
    expect(provider.isRinging, isFalse);
    expect(startCalls, 2);

    // NEW pending order ID appears -> start called!
    provider.setOrdersForTesting(pending: [makeOrder(101), makeOrder(102)]);
    expect(provider.isRinging, isTrue);
    expect(startCalls, 3);
  });

  testWidgets('OrderQueueScreen shows Silence button only while ringing, and tapping mutes', (tester) async {
    final provider = OrderQueueProvider(
      'token',
      1,
      null,
      () {},
      () {},
    );

    // Initial state: not ringing, 1 pending order
    provider.setOrdersForTesting(pending: [makeOrder(201)]);
    // Since mock callback was provided, provider.isRinging is true now!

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

    // Verify Silence button is visible while ringing
    expect(find.text('Silence'), findsOneWidget);
    expect(find.byIcon(Icons.volume_off_rounded), findsOneWidget);

    // Tap Silence button
    await tester.tap(find.text('Silence'));
    await tester.pump();

    // Verify provider is muted and button disappears
    expect(provider.isRinging, isFalse);
    expect(find.text('Silence'), findsNothing);
  });

  test('OrderQueueProvider does not ring for unpaid pending orders', () {
    int startCalls = 0;
    int stopCalls = 0;

    final provider = OrderQueueProvider(
      'token',
      1,
      null,
      () => startCalls++,
      () => stopCalls++,
    );

    provider.setOrdersForTesting(pending: [makeOrder(101, paymentStatus: 'pending')]);
    expect(provider.isRinging, isFalse);
    expect(startCalls, 0);
  });
}
