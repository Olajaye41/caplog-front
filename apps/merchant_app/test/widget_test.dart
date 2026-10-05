import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:core/ui_primitives.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:merchant_app/firebase_options.dart';
import 'package:merchant_app/main.dart';

void main() {
  test('merchant root widget is available', () {
    expect(const MerchantRoot(), isA<MerchantRoot>());
  });

  test('native platforms use Firebase values from the environment', () {
    dotenv.loadFromString(
      envString: '''
FIREBASE_API_KEY=test-api-key
FIREBASE_APP_ID=test-app-id
FIREBASE_MESSAGING_SENDER_ID=test-sender-id
FIREBASE_PROJECT_ID=test-project-id
''',
    );

    final options = FirebaseOptionsResolver.resolveForCurrentPlatform();

    expect(options, isNotNull);
    expect(options!.projectId, 'test-project-id');
  });

  testWidgets('stale order content keeps retry available', (tester) async {
    var retried = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            const Text('Previously loaded order'),
            Expanded(
              child: NetworkErrorNotice(
                message: 'temporary failure',
                stale: true,
                onRetry: () => retried = true,
              ),
            ),
          ],
        ),
      ),
    );

    expect(find.text('Previously loaded order'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Retry'));
    expect(retried, isTrue);
  });
}
