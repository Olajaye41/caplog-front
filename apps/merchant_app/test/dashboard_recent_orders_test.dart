import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:core/auth_repository.dart';
import 'package:core/auth_store.dart';
import 'package:core/models/merchant_order.dart';
import 'package:merchant_app/providers/merchant_provider.dart';
import 'package:merchant_app/providers/order_queue_provider.dart';
import 'package:merchant_app/screens/dashboard_screen.dart';
import 'package:merchant_app/screens/order_history_screen.dart';

class _TestAuthStore extends AuthStore {
  _TestAuthStore() : super(AuthRepository.instance);

  @override
  String? get token => 'test-token';
}

class _TestMerchantProvider extends MerchantProvider {
  _TestMerchantProvider() : super('test-token');

  @override
  bool get isOpen => true;

  @override
  Future<void> fetchProfile() async {}
}

class _TestOrderQueueProvider extends OrderQueueProvider {
  _TestOrderQueueProvider() : super('token', 1, null, () {}, () {});

  @override
  void init() {}

  @override
  Future<List<MerchantOrder>> fetchHistory() async => historyOrders;
}

MerchantOrder _makeOrder(int id, {MerchantOrderStatus status = MerchantOrderStatus.delivered}) {
  return MerchantOrder(
    id: id,
    merchantId: 1,
    merchantName: 'Burger Joint',
    status: status,
    paymentStatus: 'paid',
    items: const [],
    subtotal: 2500,
    orderAmount: 2500,
    deliveryFee: 500,
    total: 3000,
    deliveryAddress: '123 Test Street, Lagos',
    createdAt: DateTime.now().subtract(Duration(minutes: id * 10)),
  );
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  Widget buildDashboardApp({
    required _TestOrderQueueProvider queueProvider,
    required _TestMerchantProvider merchantProvider,
  }) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthStore>.value(value: _TestAuthStore()),
        ChangeNotifierProvider<MerchantProvider>.value(value: merchantProvider),
        ChangeNotifierProvider<OrderQueueProvider>.value(value: queueProvider),
      ],
      child: MaterialApp(
        routes: {
          '/order-history': (ctx) => const Scaffold(body: Text('Order History Screen')),
          '/order-detail': (ctx) => const Scaffold(body: Text('Order Detail Screen')),
        },
        home: const MerchantDashboardScreen(),
      ),
    );
  }

  testWidgets('displays Recent Order History section with empty state when no history orders',
      (tester) async {
    final queue = _TestOrderQueueProvider();
    final merchant = _TestMerchantProvider();
    queue.setOrdersForTesting(pending: [], preparing: [], ready: [], history: []);

    await tester.pumpWidget(buildDashboardApp(
      queueProvider: queue,
      merchantProvider: merchant,
    ));
    await tester.pump();

    // Verify Active Orders and Recent Order History section headers exist
    expect(find.text('Active Orders'), findsOneWidget);
    expect(find.text('Recent Order History'), findsOneWidget);
    expect(find.text('View All'), findsOneWidget);

    // Verify empty state is rendered
    expect(find.text('No recent order history yet'), findsOneWidget);
    expect(find.byType(HistoryOrderCard), findsNothing);
  });

  testWidgets('displays up to 5 HistoryOrderCards and View All button when history exists',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final queue = _TestOrderQueueProvider();
    final merchant = _TestMerchantProvider();
    final orders = List.generate(7, (i) => _makeOrder(i + 1));
    queue.setOrdersForTesting(
      pending: [_makeOrder(99, status: MerchantOrderStatus.pending)],
      preparing: [],
      ready: [],
      history: orders,
    );

    await tester.pumpWidget(buildDashboardApp(
      queueProvider: queue,
      merchantProvider: merchant,
    ));
    await tester.pump();

    // Verify Active Orders tab shows Incoming (1)
    expect(find.text('Incoming (1)'), findsOneWidget);

    // Verify Recent Order History renders up to 5 HistoryOrderCard widgets
    expect(find.text('Recent Order History'), findsOneWidget);
    expect(find.byType(HistoryOrderCard), findsNWidgets(5));

    // Verify view all count button is displayed
    expect(find.text('View all 7 orders in history'), findsOneWidget);

    // Verify tapping View All navigates to /order-history
    await tester.tap(find.text('View All'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Order History Screen'), findsOneWidget);
  });
}
