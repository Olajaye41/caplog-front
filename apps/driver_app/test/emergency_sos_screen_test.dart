import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:driver_app/screens/emergency_sos_screen.dart';
import 'package:core/auth_store.dart';
import 'package:core/auth_repository.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    dotenv.loadFromString(envString: 'API_URL=https://example.test');
  });

  group('RiderEmergencySosScreen Tests', () {
    testWidgets('renders confirm view initially and shows SOS activation option', (tester) async {
      await tester.pumpWidget(
        ChangeNotifierProvider<AuthStore>(
          create: (_) => AuthStore(AuthRepository.instance),
          child: const MaterialApp(
            home: RiderEmergencySosScreen(),
          ),
        ),
      );

      expect(find.text('Send an emergency alert?'), findsOneWidget);
      expect(find.text('I need help — Activate SOS'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
    });
  });
}
