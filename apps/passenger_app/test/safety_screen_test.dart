import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:core/safety_preferences.dart';
import 'package:passenger_app/screens/safety_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Widget buildTestableScreen() {
    return const MaterialApp(
      home: PassengerSafetyScreen(),
    );
  }

  testWidgets('Emergency buttons prompt confirmation dialog for 112 and 767',
      (tester) async {
    await tester.pumpWidget(buildTestableScreen());
    await tester.pumpAndSettle();

    // Tap 112 button
    final btn112 = find.textContaining('112\nNational Emergency');
    expect(btn112, findsOneWidget);
    await tester.tap(btn112);
    await tester.pumpAndSettle();

    // Confirmation dialog should appear
    expect(find.text('Call National Emergency?'), findsOneWidget);
    expect(find.text('Call 112'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);

    // Cancel dialog
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Call National Emergency?'), findsNothing);

    // Tap 767 button
    final btn767 = find.textContaining('767\nState Emergency Line');
    expect(btn767, findsOneWidget);
    await tester.tap(btn767);
    await tester.pumpAndSettle();

    // Confirmation dialog should appear
    expect(find.text('Call State Emergency Line?'), findsOneWidget);
    expect(find.text('Call 767'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets('Emergency contacts persist to SafetyPreferences', (tester) async {
    await tester.pumpWidget(buildTestableScreen());
    await tester.pumpAndSettle();

    // Initially shows empty placeholder
    expect(
      find.textContaining('No emergency contacts yet'),
      findsOneWidget,
    );

    // Tap "Add Emergency Contact"
    final addBtn = find.text('Add Emergency Contact');
    await tester.ensureVisible(addBtn);
    await tester.tap(addBtn);
    await tester.pumpAndSettle();

    // Dialog appears
    expect(find.text('Add emergency contact'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Name'),
      'Uncle Bob',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Relationship'),
      'Uncle',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Phone number'),
      '08012345678',
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    // Contact should be displayed in UI
    expect(find.text('Uncle Bob'), findsOneWidget);
    expect(find.textContaining('Uncle · 08012345678'), findsOneWidget);

    // Verify persisted in SafetyPreferences
    final savedContacts = await SafetyPreferences.instance.loadContacts();
    expect(savedContacts.length, 1);
    expect(savedContacts.first.name, 'Uncle Bob');
    expect(savedContacts.first.phone, '08012345678');
  });

  testWidgets('Safety settings persist toggle state changes', (tester) async {
    await tester.pumpWidget(buildTestableScreen());
    await tester.pumpAndSettle();

    // Check defaults
    final autoShareTile = find.widgetWithText(SwitchListTile, 'Auto-share Deliveries');
    expect(autoShareTile, findsOneWidget);
    final SwitchListTile autoShareWidget = tester.widget(autoShareTile);
    expect(autoShareWidget.value, isTrue);

    // Toggle auto-share off
    await tester.tap(autoShareTile);
    await tester.pumpAndSettle();

    final SwitchListTile updatedTile = tester.widget(autoShareTile);
    expect(updatedTile.value, isFalse);

    // Verify persisted in SafetyPreferences
    final savedSettings = await SafetyPreferences.instance.loadSettings();
    expect(savedSettings.autoShare, isFalse);
  });
}
