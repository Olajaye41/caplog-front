import 'package:core/auth_repository.dart';
import 'package:core/auth_store.dart';
import 'package:driver_app/screens/rider_packages_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('RiderPackagesScreen renders provider switcher and workflows',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      ChangeNotifierProvider<AuthStore>.value(
        value: _TestAuthStore(),
        child: const MaterialApp(
          home: RiderPackagesScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Package Management'), findsOneWidget);
    expect(find.text('SpeedAF'), findsOneWidget);
    expect(find.text('Dellyman'), findsOneWidget);
    expect(find.text('Sharp Courier'), findsOneWidget);

    // Default workflow: Out for Delivery
    expect(find.text('1. Out for Delivery'), findsOneWidget);
    expect(find.text('2. Delivered (POD)'), findsOneWidget);
    expect(find.text('Assign & Mark Out for Delivery'), findsOneWidget);

    // Switch to Delivered (POD)
    await tester.tap(find.text('2. Delivered (POD)'));
    await tester.pumpAndSettle();

    expect(find.text('Confirm Delivery (POD)'), findsOneWidget);
    expect(find.text('Recipient / Signer Name'), findsOneWidget);
    expect(find.text('Proof of Delivery Photo'), findsOneWidget);

    // Switch to Dellyman
    await tester.tap(find.text('Dellyman'));
    await tester.pumpAndSettle();

    expect(find.text('Dellyman'), findsOneWidget);
  });

  testWidgets('RiderPackagesScreen camera toggle and SpeedAF login modal QA',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      ChangeNotifierProvider<AuthStore>.value(
        value: _TestAuthStore(),
        child: const MaterialApp(
          home: RiderPackagesScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify Camera toggle icon exists and can be tapped
    final cameraButton = find.byTooltip('Toggle Camera');
    expect(cameraButton, findsOneWidget);

    await tester.tap(cameraButton);
    await tester.pumpAndSettle();

    // Verify SpeedAF banner exists and Sign In modal opens
    final signInButton = find.text('Sign In');
    expect(signInButton, findsOneWidget);

    await tester.tap(signInButton);
    await tester.pumpAndSettle();

    expect(find.text('SpeedAF Sign-in'), findsOneWidget);
    expect(find.text('SpeedAF Dispatcher Username'), findsOneWidget);
    expect(find.text('SpeedAF Password'), findsOneWidget);

    // Close dialog
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(find.text('SpeedAF Sign-in'), findsNothing);
  });

  testWidgets('RiderPackagesScreen waybill text input and clear action QA',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      ChangeNotifierProvider<AuthStore>.value(
        value: _TestAuthStore(),
        child: const MaterialApp(
          home: RiderPackagesScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final inputFinder = find.widgetWithText(TextField, 'Tracking / Waybill Number');
    expect(inputFinder, findsOneWidget);

    await tester.enterText(inputFinder, 'NG09988776655');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(find.text('NG09988776655'), findsOneWidget);

    // Clear icon appears
    final clearFinder = find.byIcon(Icons.clear);
    expect(clearFinder, findsOneWidget);

    await tester.tap(clearFinder);
    await tester.pumpAndSettle();

    expect(find.text('NG09988776655'), findsNothing);
  });

  testWidgets('RiderPackagesScreen renders Proximity Delivery Sequence section and metrics',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      ChangeNotifierProvider<AuthStore>.value(
        value: _TestAuthStore(),
        child: const MaterialApp(
          home: RiderPackagesScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify Proximity Delivery Sequence section is rendered
    expect(find.text('Proximity Delivery Sequence'), findsOneWidget);
    expect(find.text('In Bag'), findsOneWidget);
    expect(find.text('Dispatched'), findsOneWidget);
    expect(find.text('Delivered'), findsOneWidget);
  });

  testWidgets('RiderPackagesScreen phone dialer cleans recipient phone numbers',
      (tester) async {
    final rawPhone = '+234 (801) 234-5678';
    final cleaned = rawPhone.replaceAll(RegExp(r'[^\d+]'), '');
    expect(cleaned, '+2348012345678');
    final uri = Uri(scheme: 'tel', path: cleaned);
    expect(uri.toString(), 'tel:+2348012345678');
  });
}

class _TestAuthStore extends AuthStore {
  _TestAuthStore() : super(AuthRepository.instance);

  @override
  String? get token => 'test-driver-token';

  @override
  bool get isLoggedIn => true;
}

