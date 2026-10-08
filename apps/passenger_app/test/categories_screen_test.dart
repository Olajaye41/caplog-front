import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:core/api_client.dart';
import 'package:core/auth_repository.dart';
import 'package:core/auth_store.dart';
import 'package:passenger_app/services/passenger_badge_store.dart';
import 'package:passenger_app/providers/order_state_notifier.dart';
import 'package:passenger_app/widgets/passenger_bottom_nav.dart';
import 'package:passenger_app/screens/categories_screen.dart';

class _TestAuthStore extends AuthStore {
  _TestAuthStore() : super(AuthRepository.instance);
  @override
  String? get token => 'test-token';
}

class _MockHttpClient extends http.BaseClient {
  static const Map<String, dynamic> _defaultCategories = {
    'categories': [
      {
        'id': 1,
        'name': 'Food & Dining',
        'description': 'Delicious meals and snacks',
        'sort_order': 1,
      },
      {
        'id': 2,
        'name': 'Groceries',
        'description': 'Fresh vegetables and fruits',
        'sort_order': 2,
      },
      {
        'id': 3,
        'name': 'Pharmacy',
        'description': 'Medicines and first aid',
        'sort_order': 3,
      }
    ]
  };

  static const Map<String, dynamic> _defaultMerchants = {
    'merchants': [
      {
        'id': 101,
        'business_name': 'Tasty Bites Burgers',
        'category_name': 'Food & Dining',
        'address': '12 Market Road',
        'lat': 6.5244,
        'lng': 3.3792,
        'is_open': true,
        'rating': 4.8,
        'estimated_minutes': 20,
      },
      {
        'id': 104,
        'business_name': 'Night Bites Diner',
        'category_name': 'Food & Dining',
        'address': '14 Market Road',
        'lat': 6.5245,
        'lng': 3.3793,
        'is_open': false,
        'rating': 3.5,
        'estimated_minutes': 50,
      },
      {
        'id': 102,
        'business_name': 'Fresh Foods Mart',
        'category_name': 'Groceries',
        'address': '45 Central Ave',
        'lat': 6.5250,
        'lng': 3.3800,
        'is_open': false,
        'rating': 3.8,
        'estimated_minutes': 45,
      },
      {
        'id': 103,
        'business_name': 'MedPlus Pharmacy',
        'category_name': 'Pharmacy',
        'address': '88 Health Street',
        'lat': 6.5260,
        'lng': 3.3810,
        'is_open': true,
        'rating': 4.9,
        'estimated_minutes': 15,
      },
    ],
    'categories': [
      {'id': 1, 'name': 'Food & Dining'},
      {'id': 2, 'name': 'Groceries'},
      {'id': 3, 'name': 'Pharmacy'},
    ],
  };

  _MockHttpClient();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final path = request.url.path;
    String body = '{}';
    int status = 200;

    if (path.contains('merchant-categories')) {
      body = jsonEncode(_defaultCategories);
    } else if (path.contains('merchants')) {
      body = jsonEncode(_defaultMerchants);
    }

    return http.StreamedResponse(
      Stream.value(utf8.encode(body)),
      status,
      headers: {'content-type': 'application/json'},
    );
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  Widget buildTestableWidget({
    required Widget child,
    NavigatorObserver? navigatorObserver,
    Map<String, WidgetBuilder>? routes,
  }) {
    final authStore = _TestAuthStore();
    final badgeStore = PassengerBadgeStore();
    final orderNotifier = OrderStateNotifier(
      tokenProvider: () => 'test-token',
      baseUrl: 'http://localhost',
    );

    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthStore>.value(value: authStore),
        ChangeNotifierProvider<PassengerBadgeStore>.value(value: badgeStore),
        ChangeNotifierProvider<OrderStateNotifier>.value(value: orderNotifier),
      ],
      child: MaterialApp(
        navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
        routes: routes ?? {},
        home: child,
      ),
    );
  }

  testWidgets('PassengerBottomNav displays "Shop" at index 2 and handles tap', (tester) async {
    await tester.pumpWidget(
      buildTestableWidget(
        routes: {
          '/shop': (_) => const Scaffold(body: Text('Shop Screen Destination')),
          '/home': (_) => const Scaffold(body: Text('Home')),
          '/history': (_) => const Scaffold(body: Text('History')),
          '/notifications': (_) => const Scaffold(body: Text('Notifications')),
          '/menu': (_) => const Scaffold(body: Text('Menu')),
        },
        child: Builder(
          builder: (context) {
            return const Scaffold(
              bottomNavigationBar: PassengerBottomNav(currentIndex: 0),
            );
          },
        ),
      ),
    );

    expect(find.text('Shop'), findsOneWidget);
    expect(find.text('Categories'), findsNothing);
    expect(find.text('Orders'), findsNothing);

    await tester.tap(find.text('Shop'));
    await tester.pumpAndSettle();

    expect(find.text('Shop Screen Destination'), findsOneWidget);
  });

  testWidgets('CategoriesScreen renders two-column layout with sidebar and in-category vendors', (tester) async {
    final mockClient = _MockHttpClient();
    final apiClient = ApiClient(baseUrl: 'http://localhost', client: mockClient);

    await tester.pumpWidget(
      buildTestableWidget(
        child: CategoriesScreen(apiClient: apiClient),
      ),
    );

    await tester.pump();
    await tester.pumpAndSettle();

    // Verify search bar exists
    expect(find.byType(TextField), findsOneWidget);

    // Verify left sidebar categories exist and "For you" / "All Stores" do NOT exist
    expect(find.text('For you'), findsNothing);
    expect(find.text('All Stores'), findsNothing);
    expect(find.text('Food & Dining'), findsWidgets);
    expect(find.text('Groceries'), findsWidgets);
    expect(find.text('Pharmacy'), findsWidgets);

    // Default first category "Food & Dining" should show its merchants
    expect(find.text('Tasty Bites Burgers'), findsOneWidget);
    expect(find.text('Night Bites Diner'), findsOneWidget);
    expect(find.text('Fresh Foods Mart'), findsNothing);
    expect(find.text('MedPlus Pharmacy'), findsNothing);

    // Verify filter chips exist
    expect(find.text('All'), findsOneWidget);
    expect(find.text('🟢 Open Now'), findsOneWidget);
    expect(find.text('⭐ Top Rated'), findsOneWidget);
    expect(find.text('⚡ Fast Delivery'), findsOneWidget);
  });

  testWidgets('Selecting a category in left sidebar updates vendors on the right', (tester) async {
    final mockClient = _MockHttpClient();
    final apiClient = ApiClient(baseUrl: 'http://localhost', client: mockClient);

    await tester.pumpWidget(
      buildTestableWidget(
        child: CategoriesScreen(apiClient: apiClient),
      ),
    );

    await tester.pump();
    await tester.pumpAndSettle();

    // Tap "Pharmacy" in the left sidebar
    await tester.tap(find.text('Pharmacy').first);
    await tester.pumpAndSettle();

    // Right pane should now show MedPlus Pharmacy, but not Tasty Bites or Fresh Foods
    expect(find.text('MedPlus Pharmacy'), findsOneWidget);
    expect(find.text('Tasty Bites Burgers'), findsNothing);
    expect(find.text('Fresh Foods Mart'), findsNothing);

    // Tap "Groceries" in the left sidebar
    await tester.tap(find.text('Groceries').first);
    await tester.pumpAndSettle();

    expect(find.text('Fresh Foods Mart'), findsOneWidget);
    expect(find.text('MedPlus Pharmacy'), findsNothing);
  });

  testWidgets('In-category filter chips filter vendors properly', (tester) async {
    final mockClient = _MockHttpClient();
    final apiClient = ApiClient(baseUrl: 'http://localhost', client: mockClient);

    await tester.pumpWidget(
      buildTestableWidget(
        child: CategoriesScreen(apiClient: apiClient),
      ),
    );

    await tester.pump();
    await tester.pumpAndSettle();

    // Initially in "Food & Dining", both vendors visible
    expect(find.text('Tasty Bites Burgers'), findsOneWidget);
    expect(find.text('Night Bites Diner'), findsOneWidget);

    // Tap "🟢 Open Now" filter chip
    await tester.tap(find.text('🟢 Open Now'));
    await tester.pumpAndSettle();

    // Night Bites Diner is closed (isOpen: false) -> should be filtered out
    expect(find.text('Tasty Bites Burgers'), findsOneWidget);
    expect(find.text('Night Bites Diner'), findsNothing);

    // Tap "⭐ Top Rated" filter chip
    await tester.tap(find.text('⭐ Top Rated'));
    await tester.pumpAndSettle();

    // Only ratings >= 4.0 (Tasty Bites 4.8). Night Bites 3.5 is filtered out
    expect(find.text('Tasty Bites Burgers'), findsOneWidget);
    expect(find.text('Night Bites Diner'), findsNothing);
  });

  testWidgets('Search query filters vendors in real time', (tester) async {
    final mockClient = _MockHttpClient();
    final apiClient = ApiClient(baseUrl: 'http://localhost', client: mockClient);

    await tester.pumpWidget(
      buildTestableWidget(
        child: CategoriesScreen(apiClient: apiClient),
      ),
    );

    await tester.pump();
    await tester.pumpAndSettle();

    // Enter search text
    await tester.enterText(find.byType(TextField), 'Burger');
    await tester.pumpAndSettle();

    expect(find.text('Tasty Bites Burgers'), findsOneWidget);
    expect(find.text('Night Bites Diner'), findsNothing);

    // Clear search
    await tester.tap(find.byIcon(Icons.cancel_rounded));
    await tester.pumpAndSettle();

    expect(find.text('Tasty Bites Burgers'), findsOneWidget);
    expect(find.text('Night Bites Diner'), findsOneWidget);
  });

  testWidgets('Tapping a vendor card navigates to /store with vendor details', (tester) async {
    final mockClient = _MockHttpClient();
    final apiClient = ApiClient(baseUrl: 'http://localhost', client: mockClient);

    Object? capturedArgs;

    await tester.pumpWidget(
      buildTestableWidget(
        routes: {
          '/store': (context) {
            capturedArgs = ModalRoute.of(context)?.settings.arguments;
            return const Scaffold(body: Text('Store Detail Screen'));
          },
        },
        child: CategoriesScreen(apiClient: apiClient),
      ),
    );

    await tester.pump();
    await tester.pumpAndSettle();

    // Tap on Tasty Bites Burgers vendor card
    await tester.tap(find.text('Tasty Bites Burgers'));
    await tester.pumpAndSettle();

    expect(find.text('Store Detail Screen'), findsOneWidget);
    expect(capturedArgs, isA<Map>());
    expect((capturedArgs as Map)['id'], 101);
  });

  testWidgets('CategoriesScreen does not contain "All Stores" button and renders clean search', (tester) async {
    final mockClient = _MockHttpClient();
    final apiClient = ApiClient(baseUrl: 'http://localhost', client: mockClient);

    await tester.pumpWidget(
      buildTestableWidget(
        child: CategoriesScreen(apiClient: apiClient),
      ),
    );

    await tester.pump();
    await tester.pumpAndSettle();

    // Verify "All Stores" and "For you" are not rendered
    expect(find.text('All Stores'), findsNothing);
    expect(find.text('For you'), findsNothing);

    // Search bar is rendered
    expect(find.byType(TextField), findsOneWidget);
  });
}
