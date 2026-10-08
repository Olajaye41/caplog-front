import 'package:core/ui_primitives.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Smoke test', () {
    expect(true, true);
  });

  testWidgets('stale content keeps retry available', (tester) async {
    var retried = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            const Text('Previously loaded ride'),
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

    expect(find.text('Previously loaded ride'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Retry'));
    expect(retried, isTrue);
  });
}
