import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:core/models/merchant_order.dart';
import 'package:merchant_app/providers/order_queue_provider.dart';
import 'package:merchant_app/screens/order_detail_screen.dart';

void main() {
  testWidgets('OrderDetailScreen shows prescription verification card and disables confirmation when unapproved', (tester) async {
    final rxOrder = MerchantOrder(
      id: 99,
      merchantId: 2,
      merchantName: 'MedPlus Pharmacy',
      status: MerchantOrderStatus.pending,
      items: [
        MerchantOrderItem(
          id: 10,
          name: 'Amoxicillin 500mg',
          price: 2500,
          quantity: 1,
          itemSnapshot: {
            'requires_prescription': true,
          },
        ),
      ],
      subtotal: 2500,
      orderAmount: 2500,
      deliveryFee: 1600,
      total: 4100,
      deliveryAddress: '123 Main Street',
      createdAt: DateTime.now(),
      requiresPrescription: true,
      prescriptionStatus: 'pending',
      prescriptionPhotoUrl: 'https://test.com/photo.jpg',
    );

    final provider = OrderQueueProvider('fake-token', 2);

    await tester.pumpWidget(
      ChangeNotifierProvider<OrderQueueProvider>.value(
        value: provider,
        child: MaterialApp(
          home: Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const OrderDetailScreen(),
                      settings: RouteSettings(arguments: rxOrder),
                    ),
                  );
                },
                child: const Text('Open Order'),
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Order'));
    await tester.pumpAndSettle();

    // Verify Prescription verification UI elements
    expect(find.text('PRESCRIPTION VERIFICATION'), findsOneWidget);
    expect(find.text('PENDING REVIEW'), findsOneWidget);
    expect(find.text('Rx Required'), findsOneWidget);
    expect(find.text('Approve Rx'), findsOneWidget);
    expect(find.text('Reject Rx'), findsOneWidget);

    // Verify confirmation lock banner
    expect(
      find.text('Order confirmation is locked until prescription is reviewed and approved above.'),
      findsOneWidget,
    );

    // Tap Accept should show warning snackbar because prescription is not yet approved
    await tester.ensureVisible(find.text('Accept'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Accept'));
    await tester.pump();
    expect(find.textContaining('Pharmacy regulation'), findsOneWidget);
  });
}
