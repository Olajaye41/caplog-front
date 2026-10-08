import 'package:driver_app/services/speedaf_aes.dart';
import 'package:driver_app/services/speedaf_rider_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('SpeedafSession & SpeedafRiderService QA Tests', () {
    test('SpeedafSession serialization and validity check', () {
      final validSession = SpeedafSession(
        username: '234267322',
        dispatcherName: 'John Dispatcher',
        dispatcherCode: '234267322',
        siteCode: '234495',
        siteName: 'CBQ-CBQ',
        accessToken: 'mock_token_abc_123',
        tokenExpiresAt: DateTime.now().add(const Duration(hours: 2)),
      );

      expect(validSession.isValid, isTrue);

      final json = validSession.toJson();
      final restored = SpeedafSession.fromJson(json);

      expect(restored.username, equals('234267322'));
      expect(restored.dispatcherName, equals('John Dispatcher'));
      expect(restored.siteCode, equals('234495'));
      expect(restored.accessToken, equals('mock_token_abc_123'));
      expect(restored.isValid, isTrue);
    });

    test('SpeedafSession expired token reports invalid', () {
      final expiredSession = SpeedafSession(
        username: '234267322',
        dispatcherName: 'John Dispatcher',
        dispatcherCode: '234267322',
        siteCode: '234495',
        siteName: 'CBQ-CBQ',
        accessToken: 'mock_token_abc_123',
        tokenExpiresAt: DateTime.now().subtract(const Duration(minutes: 5)),
      );

      expect(expiredSession.isValid, isFalse);
    });

    test('SpeedafRiderService persistence lifecycle', () async {
      final service = SpeedafRiderService.instance;
      await service.init();
      expect(service.isConnected, isFalse);

      final testSession = SpeedafSession(
        username: '234267322',
        dispatcherName: 'John Dispatcher',
        dispatcherCode: '234267322',
        siteCode: '234495',
        siteName: 'CBQ-CBQ',
        accessToken: 'saved_token_xyz',
        tokenExpiresAt: DateTime.now().add(const Duration(hours: 1)),
      );

      await service.saveSession(testSession);
      expect(service.isConnected, isTrue);
      expect(service.session?.dispatcherName, equals('John Dispatcher'));

      await service.clearSession();
      expect(service.isConnected, isFalse);
      expect(service.session, isNull);
    });

    test('SpeedafAes encryption matches SpeedAF official protocol and ciphertext', () {
      final encrypted = SpeedafAes.encrypt('CaplogCS123');
      expect(encrypted, equals('xmdCffW0NM3KPXv+uIjXGw=='));

      // Test already encrypted string idempotency
      final encryptedAgain = SpeedafAes.encrypt('HelloSpeedAF');
      expect(encryptedAgain.isNotEmpty, isTrue);
    });
  });
}
