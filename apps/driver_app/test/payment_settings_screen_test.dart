import 'dart:convert';

import 'package:core/api_client.dart';
import 'package:core/auth_repository.dart';
import 'package:core/auth_store.dart';
import 'package:driver_app/screens/payment_settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets('renders "Add bank account" when bank is null', (tester) async {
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
          home: RiderPaymentSettingsScreen(
            apiClient: ApiClient(
              baseUrl: 'https://example.test',
              authToken: 'test-token',
              client: _WalletClient(bank: null, minWithdrawal: 5000),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Add bank account'), findsOneWidget);
    expect(find.text('Withdraw'), findsNothing);
    expect(find.text('Bank Info'), findsNothing);
    expect(find.textContaining('Minimum withdrawal amount is NGN 5,000'),
        findsOneWidget);
  });

  testWidgets('renders "Withdraw" and "Bank Info" when bank is configured',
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
          home: RiderPaymentSettingsScreen(
            apiClient: ApiClient(
              baseUrl: 'https://example.test',
              authToken: 'test-token',
              client: _WalletClient(
                bank: {
                  'name': 'Access Bank',
                  'account': '0123456789',
                  'account_name': 'Rider Name',
                  'bank_code': '044',
                },
                minWithdrawal: 5000,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Withdraw'), findsOneWidget);
    expect(find.text('Bank Info'), findsOneWidget);
    expect(find.text('Add bank account'), findsNothing);
  });
}

class _TestAuthStore extends AuthStore {
  _TestAuthStore() : super(AuthRepository.instance);

  @override
  String? get token => 'test-token';
}

class _WalletClient extends http.BaseClient {
  final Map<String, dynamic>? bank;
  final int minWithdrawal;

  _WalletClient({required this.bank, required this.minWithdrawal});

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final path = request.url.path;
    Map<String, dynamic> data = {};

    if (path.contains('/wallet')) {
      data = {
        'wallet': {
          'id': 1,
          'balance': 15000.0,
          'transactions': [],
        },
        'pending_withdrawals': 0,
        'min_withdrawal': minWithdrawal,
        'bank': bank,
        'payment_info': [
          'Withdrawals are processed within 1-2 business days',
          'Minimum withdrawal amount is NGN 5,000',
          'No withdrawal fees for bank transfers',
          'Earnings are updated in real-time after each delivery',
        ],
      };
    } else if (path.contains('/earnings')) {
      data = {
        'week_total': 15000.0,
        'today_total': 5000.0,
        'month_total': 30000.0,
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
