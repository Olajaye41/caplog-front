import 'dart:convert';

import 'package:core/api_client.dart';
import 'package:core/auth_repository.dart';
import 'package:core/auth_store.dart';
import 'package:core/ui_primitives.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:merchant_app/screens/earnings_screen.dart';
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
          home: MerchantEarningsScreen(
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
    expect(find.text('No recent transactions'), findsNothing);
    expect(find.text('WEEKLY BREAKDOWN'), findsNothing);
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
