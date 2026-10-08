import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:driver_app/screens/navigation_screen.dart';
import 'package:driver_app/screens/dashboard_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets('BottomDeliveryInfoSheet displays immediate pickup badge when package description denotes ready immediately', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              BottomDeliveryInfoSheet(
                statusLabel: 'En route to pickup',
                pickupAddress: 'Shoprite Calabar Mall',
                dropAddress: '12 Murtala Mohammed Way',
                distLabel: '1.2 km',
                etaLabel: '4 min',
                passengerName: 'John Doe',
                passengerRating: 4.9,
                passengerTrips: 18,
                tripCode: 'TRIP-404',
                distKm: 1.2,
                earnings: '₦1,200',
                pkgDesc: 'Order from Shoprite Grocery (Ready immediately)',
                delivNotes: '1. Pickup: Shoprite [Ready Immediately - No Wait] | 2. Dropoff: Customer',
                primaryLabel: 'Arrived at Pickup',
                primaryLoading: false,
                primaryDisabled: false,
                onPrimary: () {},
                canCancel: true,
                cancelLoading: false,
                onCancel: () {},
                onCall: () {},
                onMessage: () {},
              ),
            ],
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Immediate Pickup status badge is visible in the header
    expect(find.text('Immediate Pickup'), findsOneWidget);

    // Scroll down in the bottom sheet to reveal the package overview section
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();

    expect(find.text('Ready for Immediate Pickup • No Prep Wait'), findsOneWidget);
  });

  testWidgets('RideOfferCard displays immediate pickup badge on incoming request card', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final offer = {
      'id': 101,
      'pickup_address': 'Shoprite Supermarket',
      'dropoff_address': '45 Marian Road',
      'estimated_earnings': 1500,
      'distance_km': 2.5,
      'offer_window_seconds': 25,
      'package_description': 'Groceries [READY IMMEDIATELY - NO PREP WAIT]',
      // The backend now always sends this field for merchant-order offers
      // (true when the order is ready_for_pickup); the card's badge reads
      // it directly rather than pattern-matching package_description text.
      'is_ready_immediately': true,
      'passenger': {
        'name': 'Sarah Smith',
        'rating': 4.8,
      },
    };

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: RideOfferCard(
              offer: offer,
              currency: '₦',
              isProcessing: false,
              onAccept: () {},
              onDecline: () {},
              onExpired: () {},
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Immediate Pickup • No Kitchen Wait'), findsOneWidget);
  });
}
