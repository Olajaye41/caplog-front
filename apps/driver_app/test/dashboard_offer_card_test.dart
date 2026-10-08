import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:driver_app/screens/dashboard_screen.dart';

void main() {
  Widget buildCard(Map<String, dynamic> offer) {
    return MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: RideOfferCard(
            offer: offer,
            currency: 'NGN',
            isProcessing: false,
            onAccept: () {},
            onDecline: () {},
            onExpired: () {},
          ),
        ),
      ),
    );
  }

  testWidgets('Offer card: 45s countdown timer rendered when expires 45s ahead', (tester) async {
    final offer = {
      'id': 1,
      'offer_window_seconds': 45,
      'offer_expires_at': DateTime.now().add(const Duration(seconds: 48)).toIso8601String(),
      'pickup_address': 'Pickup Point A',
      'dropoff_address': 'Dropoff Point B',
      'estimated_earnings': 1500,
    };

    await tester.pumpWidget(buildCard(offer));
    await tester.pump();

    expect(find.text('45s left'), findsOneWidget);
  });

  testWidgets('Offer card: pickup_distance_km rendered above pickup address', (tester) async {
    final offer = {
      'id': 2,
      'pickup_distance_km': 1.2,
      'pickup_address': '123 Harbor Rd',
      'dropoff_address': '456 Marina Way',
      'estimated_earnings': 1200,
    };

    await tester.pumpWidget(buildCard(offer));
    await tester.pump();

    expect(find.textContaining('1.2 km to pickup'), findsOneWidget);
  });

  testWidgets('Offer card: is_ready_immediately renders READY IMMEDIATELY badge without pkg description text', (tester) async {
    final offer = {
      'id': 3,
      'is_ready_immediately': true,
      'package_description': '',
      'pickup_address': 'Store ABC',
      'dropoff_address': 'Customer XYZ',
      'estimated_earnings': 1800,
    };

    await tester.pumpWidget(buildCard(offer));
    await tester.pump();

    expect(find.textContaining('READY IMMEDIATELY'), findsOneWidget);
  });

  testWidgets('Offer card: recipient phone is not rendered', (tester) async {
    final offer = {
      'id': 4,
      'recipient_name': 'Alice Smith',
      'recipient_phone': '08098765432',
      'pickup_address': 'Pickup Hub',
      'dropoff_address': 'Dropoff House',
      'estimated_earnings': 2000,
    };

    await tester.pumpWidget(buildCard(offer));
    await tester.pump();

    expect(find.textContaining('Alice Smith'), findsOneWidget);
    expect(find.textContaining('08098765432'), findsNothing);
  });
}
