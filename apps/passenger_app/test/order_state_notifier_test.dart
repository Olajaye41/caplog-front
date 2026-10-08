import 'package:flutter_test/flutter_test.dart';
import 'package:core/models/merchant_order.dart';
import 'package:passenger_app/providers/order_state_notifier.dart';

void main() {
  group('OrderStateNotifier Tests', () {
    test('updateOrder adds active order, updates status in memory, and removes terminal orders', () {
      final notifier = OrderStateNotifier(
        tokenProvider: () => 'token',
        baseUrl: 'https://api.example.com',
      );

      expect(notifier.activeOrders, isEmpty);
      expect(notifier.hasActive, isFalse);

      final order1 = MerchantOrder.fromJson({
        'id': 100,
        'merchant_id': 1,
        'merchant_name': 'Mama Put',
        'status': 'pending',
        'subtotal': 2000,
        'total': 2500,
      });

      // 1. Add active order in memory
      notifier.updateOrder(order1);
      expect(notifier.activeCount, 1);
      expect(notifier.hasActive, isTrue);
      expect(notifier.mostRecent?.status, MerchantOrderStatus.pending);

      // 2. Update order in memory (e.g. status transition to preparing)
      final order1Preparing = MerchantOrder.fromJson({
        'id': 100,
        'merchant_id': 1,
        'merchant_name': 'Mama Put',
        'status': 'preparing',
        'subtotal': 2000,
        'total': 2500,
      });
      notifier.updateOrder(order1Preparing);
      expect(notifier.activeCount, 1);
      expect(notifier.mostRecent?.status, MerchantOrderStatus.preparing);

      // 3. Add second active order
      final order2 = MerchantOrder.fromJson({
        'id': 101,
        'merchant_id': 2,
        'merchant_name': 'City Bakery',
        'status': 'confirmed',
        'subtotal': 1500,
        'total': 1800,
      });
      notifier.updateOrder(order2);
      expect(notifier.activeCount, 2);

      // 4. Mark order 1 as delivered (terminal status) -> automatically removed from active list
      final order1Delivered = MerchantOrder.fromJson({
        'id': 100,
        'merchant_id': 1,
        'merchant_name': 'Mama Put',
        'status': 'delivered',
        'subtotal': 2000,
        'total': 2500,
      });
      notifier.updateOrder(order1Delivered);
      expect(notifier.activeCount, 1);
      expect(notifier.mostRecent?.id, 101);

      // 5. Mark order 2 as cancelled (terminal status) -> active list becomes empty
      final order2Cancelled = MerchantOrder.fromJson({
        'id': 101,
        'merchant_id': 2,
        'merchant_name': 'City Bakery',
        'status': 'cancelled',
        'subtotal': 1500,
        'total': 1800,
      });
      notifier.updateOrder(order2Cancelled);
      expect(notifier.activeCount, 0);
      expect(notifier.hasActive, isFalse);
    });

    test('pausePolling and resumePolling control periodic polling state safely', () {
      final notifier = OrderStateNotifier(
        tokenProvider: () => '',
        baseUrl: 'https://api.example.com',
      );

      notifier.start();
      // Should pause cleanly
      notifier.pausePolling();
      // Nested pause should be supported
      notifier.pausePolling();

      // Resume from nested pause
      notifier.resumePolling();
      notifier.resumePolling();

      notifier.stop();
    });
  });
}
