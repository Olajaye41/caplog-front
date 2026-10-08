import 'dart:convert';

import 'package:core/api_client.dart';
import 'package:core/auth_repository.dart';
import 'package:core/auth_store.dart';
import 'package:core/ui_primitives.dart';
import 'package:driver_app/screens/earnings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets('initial failure does not render zero earnings as real data',
      (tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthStore>.value(
        value: _TestAuthStore(),
        child: MaterialApp(
          home: RiderEarningsScreen(
            apiClient: ApiClient(
              baseUrl: 'https://example.test',
              authToken: 'test-token',
              client: _FailingClient(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Earnings unavailable'), findsOneWidget);
    expect(find.byType(NetworkErrorNotice), findsOneWidget);
    expect(find.byType(AnimatedCounter), findsNothing);
    expect(find.text('No recent trips'), findsNothing);
    expect(find.text('OVERVIEW'), findsNothing);
  });

  testWidgets(
      'successful load renders Today, This Week, This Month, and Cash vs Commission',
      (tester) async {
    final prevHandler = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      if (details.exceptionAsString().contains('overflowed')) return;
      prevHandler?.call(details);
    };
    addTearDown(() => FlutterError.onError = prevHandler);

    tester.view.physicalSize = const Size(1400, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      ChangeNotifierProvider<AuthStore>.value(
        value: _TestAuthStore(),
        child: MaterialApp(
          home: RiderEarningsScreen(
            apiClient: ApiClient(
              baseUrl: 'https://example.test',
              authToken: 'test-token',
              client: _SuccessfulEarningsClient(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Today'), findsOneWidget);
    expect(find.text('This Week'), findsOneWidget);
    expect(find.text('This Month'), findsOneWidget);
    expect(find.text('Cash Collected'), findsOneWidget);
    expect(find.text('Commission'), findsOneWidget);
    expect(find.text('NGN 1,700'), findsOneWidget);
    expect(find.text('NGN 4,250'), findsOneWidget);
    expect(find.text('NGN 7,650'), findsOneWidget);
    expect(find.text('NGN 2,000'), findsOneWidget);
    expect(find.text('NGN 750'), findsOneWidget);
  });
}

class _TestAuthStore extends AuthStore {
  _TestAuthStore() : super(AuthRepository.instance);

  @override
  String? get token => 'test-token';
}

class _FailingClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = utf8.encode(jsonEncode(<String, dynamic>{
      'message': 'Temporary failure',
    }));
    return http.StreamedResponse(
      Stream<List<int>>.value(body),
      503,
      headers: <String, String>{'content-type': 'application/json'},
    );
  }
}

class _SuccessfulEarningsClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final path = request.url.path;
    Map<String, dynamic> data = {};
    if (path.contains('/earnings')) {
      data = {
        'currency': 'NGN',
        'week_total': 4250.0,
        'today_total': 1700.0,
        'month_total': 7650.0,
        'week_trip_count': 2,
        'cash_collected_week': 2000.0,
        'commission_week': 750.0,
        'trips': [],
      };
    } else if (path.contains('/trips')) {
      data = {'rides': []};
    }

    final body = utf8.encode(jsonEncode(data));
    return http.StreamedResponse(
      Stream<List<int>>.value(body),
      200,
      headers: <String, String>{'content-type': 'application/json'},
    );
  }
}
