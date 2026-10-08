import 'package:core/auth_repository.dart';
import 'package:core/auth_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:passenger_app/screens/otp_verification_screen.dart';
import 'package:provider/provider.dart';

void main() {
  Widget buildTestWidget({Map<String, dynamic>? args}) {
    return ChangeNotifierProvider<AuthStore>(
      create: (_) => AuthStore(AuthRepository.instance),
      child: MaterialApp(
        onGenerateRoute: (settings) {
          return MaterialPageRoute(
            builder: (_) => const PassengerOtpVerificationScreen(),
            settings: RouteSettings(
              name: '/onboarding-otp',
              arguments: args ?? {'phone': '+2347012345678', 'channel': 'sms'},
            ),
          );
        },
        initialRoute: '/onboarding-otp',
      ),
    );
  }

  testWidgets('OTP validator strictly enforces 6-digit code', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(buildTestWidget());
    await tester.pumpAndSettle();

    // Verify initial screen state
    expect(find.textContaining('Verify your'), findsOneWidget);

    final verifyBtn = find.text('Verify & continue');
    expect(verifyBtn, findsOneWidget);

    // 1. Empty field
    await tester.tap(verifyBtn);
    await tester.pumpAndSettle();
    expect(find.text('Enter the code you received'), findsOneWidget);

    // 2. 4-digit code (should now be rejected)
    final input = find.byType(TextFormField);
    await tester.enterText(input, '1234');
    await tester.tap(verifyBtn);
    await tester.pumpAndSettle();
    expect(find.text('Enter the complete 6-digit code'), findsOneWidget);

    // 3. 5-digit code (should now be rejected)
    await tester.enterText(input, '12345');
    await tester.tap(verifyBtn);
    await tester.pumpAndSettle();
    expect(find.text('Enter the complete 6-digit code'), findsOneWidget);

    // 4. 6-digit code (validator passes, error cleared)
    await tester.enterText(input, '123456');
    await tester.tap(verifyBtn);
    await tester.pump();
    expect(find.text('Enter the complete 6-digit code'), findsNothing);
  });

  testWidgets('Resend enforces 60-second cooldown on load and unlocks buttons when timer expires', (tester) async {
    await tester.pumpWidget(buildTestWidget());
    await tester.pump();

    // Cooldown is active on initial load
    expect(find.textContaining('Resend code in'), findsOneWidget);
    expect(find.text('Resend via SMS'), findsNothing);
    expect(find.text('Send via WhatsApp'), findsNothing);

    // Fast-forward 30 seconds
    await tester.pump(const Duration(seconds: 30));
    expect(find.textContaining('Resend code in 30 seconds'), findsOneWidget);
    expect(find.text('Resend via SMS'), findsNothing);

    // Fast-forward another 31 seconds (total > 60s)
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();

    // Cooldown expired: resend buttons are now visible
    expect(find.textContaining('Resend code in'), findsNothing);
    expect(find.text('Resend via SMS'), findsOneWidget);
    expect(find.text('Send via WhatsApp'), findsOneWidget);
  });
}
