import 'package:core/auth_repository.dart';
import 'package:core/auth_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:passenger_app/screens/passenger_registration_screen.dart';
import 'package:provider/provider.dart';

void main() {
  setUp(() {
    dotenv.loadFromString(envString: 'API_URL=https://example.test');
  });

  Widget buildTestWidget() {
    return ChangeNotifierProvider<AuthStore>(
      create: (_) => AuthStore(AuthRepository.instance),
      child: const MaterialApp(
        home: PassengerRegistrationScreen(),
      ),
    );
  }

  testWidgets('Email validator rejects empty, malformed, and accepts valid addresses', (tester) async {
    await tester.pumpWidget(buildTestWidget());
    await tester.pumpAndSettle();

    final emailField = find.byType(TextFormField).at(1);
    final formFinder = find.byType(Form);
    expect(formFinder, findsOneWidget);

    // 1. Submit empty email
    tester.state<FormState>(formFinder).validate();
    await tester.pumpAndSettle();
    expect(find.text('Enter your email address'), findsOneWidget);

    // 2. Submit "a@" (previously passed with .contains('@'))
    await tester.enterText(emailField, 'a@');
    tester.state<FormState>(formFinder).validate();
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid email'), findsOneWidget);

    // 3. Submit "a@b" (missing top-level domain)
    await tester.enterText(emailField, 'a@b');
    tester.state<FormState>(formFinder).validate();
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid email'), findsOneWidget);

    // 4. Submit "a@b." (trailing dot)
    await tester.enterText(emailField, 'a@b.');
    tester.state<FormState>(formFinder).validate();
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid email'), findsOneWidget);

    // 5. Submit valid email "user@domain.com"
    await tester.enterText(emailField, 'user@domain.com');
    tester.state<FormState>(formFinder).validate();
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid email'), findsNothing);
    expect(find.text('Enter your email address'), findsNothing);
  });

  testWidgets('Phone input dialog pops cleanly and proceeds past dialog context without dead-ending', (tester) async {
    await tester.pumpWidget(buildTestWidget());
    await tester.pumpAndSettle();

    // Trigger showPhoneInputDialog dynamically on the state
    final state = tester.state(find.byType(PassengerRegistrationScreen)) as dynamic;
    state.showPhoneInputDialog('google', 'test_token', 'user@example.com', 'Test User');
    await tester.pumpAndSettle();

    expect(find.text('Phone Number Required'), findsOneWidget);
    expect(find.text('Signing in as:'), findsOneWidget);
    expect(find.text('Test User'), findsOneWidget);

    final phoneInput = find.widgetWithText(TextField, 'Phone Number');
    expect(phoneInput, findsOneWidget);

    await tester.enterText(phoneInput, '+2348012345678');
    final completeBtn = find.text('Complete');
    await tester.tap(completeBtn);
    await tester.pumpAndSettle();

    // Dialog is dismissed
    expect(find.text('Phone Number Required'), findsNothing);
  });
}
