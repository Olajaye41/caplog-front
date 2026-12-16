import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:passenger_app/firebase_options.dart';

void main() {
  const bundleId = 'com.passenger.caplog';
  const web = '''
FIREBASE_APP_ID=1:123:web:abc123
FIREBASE_API_KEY=web-key
FIREBASE_MESSAGING_SENDER_ID=123
FIREBASE_PROJECT_ID=caplog
''';
  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.iOS);
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  if (const bool.fromEnvironment('CHECK_IOS_FIREBASE')) {
    test('release asset contains valid iOS settings for $bundleId', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      await dotenv.load(fileName: '.env');
      expect(
        FirebaseOptionsResolver.resolveForCurrentPlatform(),
        isNotNull,
        reason: 'Refresh APP_ENV_BASE64 in caplog_passenger with iOS settings.',
      );
    });
  }

  test('iOS skips web-only Firebase configuration', () {
    dotenv.loadFromString(envString: web);
    expect(FirebaseOptionsResolver.resolveForCurrentPlatform(), isNull);
    expect(FirebaseOptionsResolver.resolveForWeb()?.appId, '1:123:web:abc123');
  });

  test('iOS uses the passenger registration', () {
    dotenv.loadFromString(envString: '''
$web
FIREBASE_IOS_BUNDLE_ID=$bundleId
FIREBASE_IOS_APP_ID=1:123:ios:abc123
FIREBASE_IOS_API_KEY=ios-key
''');
    final options = FirebaseOptionsResolver.resolveForCurrentPlatform();
    expect(options?.iosBundleId, bundleId);
    expect(options?.appId, '1:123:ios:abc123');
    expect(options?.apiKey, 'ios-key');
  });
}
