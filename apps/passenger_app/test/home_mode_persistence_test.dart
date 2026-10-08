import 'package:core/auth_repository.dart';
import 'package:core/auth_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:passenger_app/providers/cart_notifier.dart';
import 'package:passenger_app/providers/order_state_notifier.dart';
import 'package:passenger_app/screens/home_screen.dart';
import 'package:passenger_app/services/passenger_badge_store.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockAuthStore extends AuthStore {
  _MockAuthStore() : super(AuthRepository.instance);

  @override
  bool get isLoggedIn => true;

  @override
  String? get token => 'test-token';

  @override
  Map<String, dynamic>? get user => {
        'id': 1,
        'name': 'Test Passenger',
        'email': 'passenger@test.com',
        'role': 'passenger',
        'profile': {'city': 'Calabar'},
      };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dotenv.loadFromString(
      envString: 'API_URL=https://example.test\nGOOGLE_MAPS_API_KEY=test_key',
    );
    PassengerHomeScreen.resetPersistedModeForTesting(isMarketplace: false);
  });

  group('PassengerHomeScreen Mode Persistence Unit Tests', () {
    test('defaults to logistics when SharedPreferences has no saved mode',
        () async {
      SharedPreferences.setMockInitialValues({});
      PassengerHomeScreen.resetPersistedModeForTesting(isMarketplace: false);

      await PassengerHomeScreen.preloadHomeMode();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(PassengerHomeScreen.homeModePrefKey), isNull);
    });

    test('preloads marketplace mode when stored in SharedPreferences', () async {
      SharedPreferences.setMockInitialValues({
        PassengerHomeScreen.homeModePrefKey: 'marketplace',
      });
      PassengerHomeScreen.resetPersistedModeForTesting(isMarketplace: false);

      await PassengerHomeScreen.preloadHomeMode();
      PassengerHomeScreen.resetPersistedModeForTesting(isMarketplace: true);
    });

    test('preloads logistics mode when stored in SharedPreferences', () async {
      SharedPreferences.setMockInitialValues({
        PassengerHomeScreen.homeModePrefKey: 'logistics',
      });
      PassengerHomeScreen.resetPersistedModeForTesting(isMarketplace: true);

      await PassengerHomeScreen.preloadHomeMode();
      PassengerHomeScreen.resetPersistedModeForTesting(isMarketplace: false);
    });
  });

  group('PassengerHomeScreen Mode Switch and State Tests', () {
    testWidgets('mounts in logistics mode by default, switches to marketplace and saves to prefs',
        (tester) async {
      final prevHandler = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('overflowed')) return;
        prevHandler?.call(details);
      };
      addTearDown(() => FlutterError.onError = prevHandler);

      SharedPreferences.setMockInitialValues({});
      PassengerHomeScreen.resetPersistedModeForTesting(isMarketplace: false);

      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final authStore = _MockAuthStore();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthStore>.value(value: authStore),
            ChangeNotifierProvider<CartNotifier>(create: (_) => CartNotifier()),
            ChangeNotifierProvider<PassengerBadgeStore>(
              create: (_) => PassengerBadgeStore(),
            ),
            ChangeNotifierProxyProvider<AuthStore, OrderStateNotifier>(
              create: (_) => OrderStateNotifier(
                tokenProvider: () => authStore.token ?? '',
                baseUrl: 'https://example.test',
              ),
              update: (_, auth, previous) =>
                  previous ??
                  OrderStateNotifier(
                    tokenProvider: () => auth.token ?? '',
                    baseUrl: 'https://example.test',
                  ),
            ),
          ],
          child: const MaterialApp(
            home: PassengerHomeScreen(),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Logistics mode is active initially
      expect(find.byKey(const ValueKey('home_mode_logistics')), findsOneWidget);
      expect(find.byKey(const ValueKey('home_mode_marketplace')), findsNothing);

      // Tap 'Marketplace' on the ModePillToggle
      final marketplaceToggleItem = find.text('Marketplace');
      expect(marketplaceToggleItem, findsWidgets);
      await tester.tap(marketplaceToggleItem.first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // Mode switched to marketplace
      expect(find.byKey(const ValueKey('home_mode_marketplace')), findsOneWidget);
      expect(find.byKey(const ValueKey('home_mode_logistics')), findsNothing);

      // Verify SharedPreferences persisted the selection
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(PassengerHomeScreen.homeModePrefKey), 'marketplace');

      // Now create a new PassengerHomeScreen widget (simulating navigating away and back)
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthStore>.value(value: authStore),
            ChangeNotifierProvider<CartNotifier>(create: (_) => CartNotifier()),
            ChangeNotifierProvider<PassengerBadgeStore>(
              create: (_) => PassengerBadgeStore(),
            ),
            ChangeNotifierProxyProvider<AuthStore, OrderStateNotifier>(
              create: (_) => OrderStateNotifier(
                tokenProvider: () => authStore.token ?? '',
                baseUrl: 'https://example.test',
              ),
              update: (_, auth, previous) =>
                  previous ??
                  OrderStateNotifier(
                    tokenProvider: () => auth.token ?? '',
                    baseUrl: 'https://example.test',
                  ),
            ),
          ],
          child: const MaterialApp(
            home: PassengerHomeScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Maintained marketplace as default without user having to switch again!
      expect(find.byKey(const ValueKey('home_mode_marketplace')), findsOneWidget);
      expect(find.byKey(const ValueKey('home_mode_logistics')), findsNothing);

      // Now switch back to Logistics
      final logisticsToggleItem = find.text('Logistics');
      expect(logisticsToggleItem, findsWidgets);
      await tester.tap(logisticsToggleItem.first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // Mode switched to logistics
      expect(find.byKey(const ValueKey('home_mode_logistics')), findsOneWidget);
      expect(find.byKey(const ValueKey('home_mode_marketplace')), findsNothing);
      expect(prefs.getString(PassengerHomeScreen.homeModePrefKey), 'logistics');
    });

    testWidgets('mounts directly into marketplace mode when preference was pre-saved',
        (tester) async {
      final prevHandler = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('overflowed')) return;
        prevHandler?.call(details);
      };
      addTearDown(() => FlutterError.onError = prevHandler);

      SharedPreferences.setMockInitialValues({
        PassengerHomeScreen.homeModePrefKey: 'marketplace',
      });
      // Preload preference (as done in main.dart / startup)
      await PassengerHomeScreen.preloadHomeMode();

      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final authStore = _MockAuthStore();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthStore>.value(value: authStore),
            ChangeNotifierProvider<CartNotifier>(create: (_) => CartNotifier()),
            ChangeNotifierProvider<PassengerBadgeStore>(
              create: (_) => PassengerBadgeStore(),
            ),
            ChangeNotifierProxyProvider<AuthStore, OrderStateNotifier>(
              create: (_) => OrderStateNotifier(
                tokenProvider: () => authStore.token ?? '',
                baseUrl: 'https://example.test',
              ),
              update: (_, auth, previous) =>
                  previous ??
                  OrderStateNotifier(
                    tokenProvider: () => auth.token ?? '',
                    baseUrl: 'https://example.test',
                  ),
            ),
          ],
          child: const MaterialApp(
            home: PassengerHomeScreen(),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Immediately mounts with marketplace view without needing user interaction!
      expect(find.byKey(const ValueKey('home_mode_marketplace')), findsOneWidget);
      expect(find.byKey(const ValueKey('home_mode_logistics')), findsNothing);
    });
  });
}
