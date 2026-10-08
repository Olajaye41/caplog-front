import 'package:core/auth_repository.dart';
import 'package:core/auth_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:passenger_app/screens/forgot_password_screen.dart';
import 'package:passenger_app/screens/login_screen.dart';
import 'package:provider/provider.dart';

void main() {
  setUp(() {
    dotenv.loadFromString(envString: 'API_URL=https://example.test');
  });

  Widget buildLoginWidget() {
    return ChangeNotifierProvider<AuthStore>(
      create: (_) => AuthStore(AuthRepository.instance),
      child: const MaterialApp(
        home: PassengerLoginScreen(),
      ),
    );
  }

  Widget buildForgotPasswordWidget() {
    return ChangeNotifierProvider<AuthStore>(
      create: (_) => AuthStore(AuthRepository.instance),
      child: const MaterialApp(
        home: ForgotPasswordScreen(),
      ),
    );
  }

  group('Login Password Policy', () {
    testWidgets('Password validator requires at least 6 characters', (tester) async {
      await tester.pumpWidget(buildLoginWidget());
      await tester.pumpAndSettle();

      final formFinder = find.byType(Form);
      expect(formFinder, findsOneWidget);

      // Password is the second TextFormField on the login screen
      final passwordField = find.byType(TextFormField).at(1);

      // 1. Empty password
      tester.state<FormState>(formFinder).validate();
      await tester.pumpAndSettle();
      expect(find.text('Enter your password'), findsOneWidget);

      // 2. Password of 4 chars (previously accepted, now rejected)
      await tester.enterText(passwordField, '1234');
      tester.state<FormState>(formFinder).validate();
      await tester.pumpAndSettle();
      expect(find.text('Password must be at least 6 characters'), findsOneWidget);

      // 3. Password of 5 chars (still rejected)
      await tester.enterText(passwordField, '12345');
      tester.state<FormState>(formFinder).validate();
      await tester.pumpAndSettle();
      expect(find.text('Password must be at least 6 characters'), findsOneWidget);

      // 4. Password of 6 chars (accepted)
      await tester.enterText(passwordField, '123456');
      tester.state<FormState>(formFinder).validate();
      await tester.pumpAndSettle();
      expect(find.text('Password must be at least 6 characters'), findsNothing);
      expect(find.text('Enter your password'), findsNothing);
    });
  });

  group('Forgot Password Mid-Flow Phone Number Correction', () {
    testWidgets('Once code is sent, Change button allows correcting mistyped phone number', (tester) async {
      await tester.pumpWidget(buildForgotPasswordWidget());
      await tester.pumpAndSettle();

      // Initially, Change button is not present, and Send Code is shown
      expect(find.text('Send Code'), findsOneWidget);
      expect(find.text('Change'), findsNothing);

      // Simulate code sent
      final state = tester.state(find.byType(ForgotPasswordScreen)) as dynamic;
      state.setCodeSentForTesting(true);
      await tester.pumpAndSettle();

      // Verify mid-flow state: Change button appears in phone suffix, Reset Password button is shown
      expect(find.text('Change'), findsOneWidget);
      expect(find.text('Reset Password'), findsOneWidget);

      // Tap Change button to correct phone number
      await tester.tap(find.text('Change'));
      await tester.pumpAndSettle();

      // State is reset back to initial phone input mode: Change button disappears, Send Code button returns
      expect(find.text('Change'), findsNothing);
      expect(find.text('Send Code'), findsOneWidget);
    });
  });
}
