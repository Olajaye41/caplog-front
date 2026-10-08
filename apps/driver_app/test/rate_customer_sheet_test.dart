import 'dart:convert';

import 'package:core/api_client.dart';
import 'package:core/auth_repository.dart';
import 'package:core/auth_store.dart';
import 'package:driver_app/widgets/rate_customer_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets('RateCustomerSheet displays customer name, stars, notes, and can submit rating', (tester) async {
    tester.view.physicalSize = const Size(1200, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    Map<String, dynamic>? capturedBody;

    final client = _MockHttpClient((request) async {
      if (request.url.path.contains('/driver/rate-customer')) {
        capturedBody = jsonDecode(await request.finalize().bytesToString()) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({'success': true, 'message': 'Rating submitted'}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('{}', 200, headers: {'content-type': 'application/json'});
    });

    final apiClient = ApiClient(
      baseUrl: 'https://example.test',
      authToken: 'fake-driver-token',
      client: client,
    );

    bool? result;

    await tester.pumpWidget(
      ChangeNotifierProvider<AuthStore>.value(
        value: _TestAuthStore(),
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () async {
                  result = await RateCustomerSheet.show(
                    ctx,
                    rideId: 101,
                    customerName: 'Sarah Connor',
                    apiClient: apiClient,
                  );
                },
                child: const Text('Open Sheet'),
              ),
            ),
          ),
        ),
      ),
    );

    // Tap to open sheet
    await tester.tap(find.text('Open Sheet'));
    await tester.pumpAndSettle();

    // Verify header and name
    expect(find.text('Rate Sarah Connor'), findsOneWidget);
    expect(find.text('Submit Rating'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);

    // Default rating is 0 stars -> 5 outline stars
    expect(find.byIcon(Icons.star_rounded), findsNothing);
    expect(find.byIcon(Icons.star_outline_rounded), findsNWidgets(5));

    // Tap the 4th star to change to 4
    final stars = find.byType(IconButton);
    expect(stars, findsNWidgets(5));
    await tester.tap(stars.at(3));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.star_rounded), findsNWidgets(4));
    expect(find.byIcon(Icons.star_outline_rounded), findsNWidgets(1));

    // Enter review note
    await tester.enterText(find.byType(TextField), 'Great customer, fast handover!');
    await tester.pumpAndSettle();

    // Tap submit rating
    await tester.tap(find.text('Submit Rating'));
    await tester.pumpAndSettle();

    expect(result, isTrue);
    expect(find.text('Rate Sarah Connor'), findsNothing);
    expect(capturedBody, isNotNull);
    expect(capturedBody!['ride_id'], 101);
    expect(capturedBody!['rating'], 4);
    expect(capturedBody!['feedback'], 'Great customer, fast handover!');
  });

  testWidgets('RateCustomerSheet skip button dismisses with false', (tester) async {
    tester.view.physicalSize = const Size(1200, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    bool? result;

    await tester.pumpWidget(
      ChangeNotifierProvider<AuthStore>.value(
        value: _TestAuthStore(),
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () async {
                  result = await RateCustomerSheet.show(
                    ctx,
                    rideId: 102,
                  );
                },
                child: const Text('Open Sheet'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Sheet'));
    await tester.pumpAndSettle();

    expect(find.text('Rate Customer'), findsOneWidget);

    // Tap Skip
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();

    expect(result, isFalse);
    expect(find.text('Rate Customer'), findsNothing);
  });
}

class _TestAuthStore extends AuthStore {
  _TestAuthStore() : super(AuthRepository.instance);

  @override
  String? get token => 'fake-driver-token';
}

class _MockHttpClient extends http.BaseClient {
  final Future<http.Response> Function(http.BaseRequest request) _handler;
  _MockHttpClient(this._handler);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final res = await _handler(request);
    return http.StreamedResponse(
      Stream<List<int>>.value(res.bodyBytes),
      res.statusCode,
      headers: res.headers,
    );
  }
}
