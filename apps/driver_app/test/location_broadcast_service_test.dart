import 'package:driver_app/services/location_broadcast_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LocationBroadcastService State Tests', () {
    late LocationBroadcastService service;

    setUp(() {
      service = LocationBroadcastService();
    });

    tearDown(() {
      service.dispose();
    });

    test('initial state is inactive and not broadcasting', () {
      expect(service.isActive, isFalse);
      expect(service.hasActiveRide, isFalse);
      expect(service.isBroadcasting, isFalse);
      expect(service.isTransmitting, isFalse);
      expect(service.lastSuccessPingAt, isNull);
    });

    test('updateState updates isActive and hasActiveRide and notifies listeners', () {
      int notifyCount = 0;
      service.addListener(() => notifyCount++);

      service.updateState(token: 'mock_token', isActive: true);
      expect(service.isActive, isTrue);
      expect(service.hasActiveRide, isFalse);
      expect(notifyCount, 1);

      service.updateState(token: 'mock_token', isActive: true, hasActiveRide: true);
      expect(service.hasActiveRide, isTrue);
      expect(notifyCount, 2);

      // No-op update should not notify
      service.updateState(token: 'mock_token', isActive: true, hasActiveRide: true);
      expect(notifyCount, 2);

      service.updateState(token: 'mock_token', isActive: false, hasActiveRide: false);
      expect(service.isActive, isFalse);
      expect(service.hasActiveRide, isFalse);
      expect(notifyCount, 3);
    });

    test('setActive and setHasActiveRide convenience helpers trigger state updates', () {
      int notifyCount = 0;
      service.addListener(() => notifyCount++);

      service.updateAuth('token_123');
      expect(notifyCount, 1);

      service.setActive(true);
      expect(service.isActive, isTrue);
      expect(notifyCount, 2);

      service.setHasActiveRide(true);
      expect(service.hasActiveRide, isTrue);
      expect(notifyCount, 3);
    });
  });
}
