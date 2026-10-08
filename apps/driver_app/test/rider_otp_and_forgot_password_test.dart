import 'package:core/auth_repository.dart';
import 'package:core/auth_store.dart';
import 'package:driver_app/screens/rider_forgot_password_screen.dart';
import 'package:driver_app/screens/rider_otp_verification_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    dotenv.loadFromString(envString: 'API_URL=https://example.test');
  });

  Widget buildOtpWidget({Map<String, dynamic>? args}) {
    return ChangeNotifierProvider<AuthStore>(
      create: (_) => AuthStore(AuthRepository.instance),
      child: MaterialApp(
        onGenerateRoute: (settings) {
          return MaterialPageRoute(
            builder: (_) => const RiderOtpVerificationScreen(),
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

  Widget buildForgotPasswordWidget() {
    return ChangeNotifierProvider<AuthStore>(
      create: (_) => AuthStore(AuthRepository.instance),
      child: const MaterialApp(
        home: RiderForgotPasswordScreen(),
      ),
    );
  }

  group('Driver App OTP Verification Screen', () {
    testWidgets('OTP validator strictly enforces 6-digit code', (tester) async {
      await tester.pumpWidget(buildOtpWidget());
      await tester.pumpAndSettle();

      expect(find.text('Verify your number'), findsOneWidget);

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
      await tester.pumpWidget(buildOtpWidget());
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
  });

  group('Driver App Forgot Password Mid-Flow Phone Number Correction', () {
    testWidgets('Once code is sent, Change button allows correcting mistyped phone number', (tester) async {
      await tester.pumpWidget(buildForgotPasswordWidget());
      await tester.pumpAndSettle();

      // Initially, Change button is not present, and Send Code is shown
      expect(find.widgetWithText(ElevatedButton, 'Send Code'), findsOneWidget);
      expect(find.text('Change'), findsNothing);

      // Simulate code sent
      final state = tester.state(find.byType(RiderForgotPasswordScreen)) as dynamic;
      state.setCodeSentForTesting(true);
      await tester.pumpAndSettle();

      // Verify mid-flow state: Change button appears in phone suffix, Reset Password button is shown
      expect(find.text('Change'), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'Reset Password'), findsOneWidget);

      // Tap Change button to correct phone number
      await tester.tap(find.text('Change'));
      await tester.pumpAndSettle();

      // State is reset back to initial phone input mode: Change button disappears, Send Code button returns
      expect(find.text('Change'), findsNothing);
      expect(find.widgetWithText(ElevatedButton, 'Send Code'), findsOneWidget);
    });
  });
}
