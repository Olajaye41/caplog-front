import 'dart:convert';
import 'package:core/app_update/app_update_service.dart';
import 'package:core/auth_repository.dart';
import 'package:core/auth_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:passenger_app/screens/splash_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockClient extends http.BaseClient {
  _MockClient(this.handler);
  final Future<http.Response> Function(http.BaseRequest request) handler;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = await handler(request);
    return http.StreamedResponse(
      Stream.value(utf8.encode(response.body)),
      response.statusCode,
      headers: response.headers,
    );
  }
}

class _MockAppUpdateService extends AppUpdateService {
  @override
  Future<AppUpdateInfo?> check({required String appKey}) async => null;
}

class _InMemorySecureStorage extends FlutterSecureStorage {
  final map = <String, String>{};

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => map[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value != null) {
      map[key] = value;
    } else {
      map.remove(key);
    }
  }

  @override
  Future<void> delete({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    map.remove(key);
  }
}

void main() {
  setUp(() {
    dotenv.loadFromString(envString: 'API_URL=https://example.test');
    SharedPreferences.setMockInitialValues({});
  });

  Widget buildSplashWidget(AuthStore authStore) {
    return ChangeNotifierProvider<AuthStore>.value(
      value: authStore,
      child: MaterialApp(
        routes: {
          '/splash': (_) => PassengerSplashScreen(
                appUpdateService: _MockAppUpdateService(),
              ),
          '/home': (_) => const Scaffold(body: Text('Home Screen')),
          '/login': (_) => const Scaffold(body: Text('Login Screen')),
        },
        initialRoute: '/splash',
      ),
    );
  }

  testWidgets('Splash routes unauthenticated user straight to /login', (tester) async {
    final storage = _InMemorySecureStorage();
    await AuthRepository.instance.init(secureStorage: storage);
    await AuthRepository.instance.clear();
    final authStore = AuthStore(AuthRepository.instance);

    await tester.pumpWidget(buildSplashWidget(authStore));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pumpAndSettle();

    expect(find.text('Login Screen'), findsOneWidget);
    expect(find.text('Home Screen'), findsNothing);
  });

  testWidgets('Splash routes stale/expired token to /login instead of /home on 401', (tester) async {
    final storage = _InMemorySecureStorage();
    await AuthRepository.instance.init(secureStorage: storage);
    await AuthRepository.instance.saveAuth('expired-stale-token', {'id': 99, 'name': 'Stale User'});

    final client = _MockClient((request) async {
      if (request.url.path.contains('/me')) {
        return http.Response(jsonEncode({'message': 'Unauthenticated'}), 401);
      }
      return http.Response('{}', 200);
    });

    final authStore = AuthStore(AuthRepository.instance, client: client);
    AuthRepository.instance.setOnUnauthorized(() {
      authStore.logout();
    });

    await tester.pumpWidget(buildSplashWidget(authStore));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pumpAndSettle();

    expect(find.text('Login Screen'), findsOneWidget);
    expect(find.text('Home Screen'), findsNothing);
    expect(authStore.isLoggedIn, isFalse);
    expect(AuthRepository.instance.token, isNull);
  });

  testWidgets('Splash routes valid token to /home after session validation', (tester) async {
    final storage = _InMemorySecureStorage();
    await AuthRepository.instance.init(secureStorage: storage);
    await AuthRepository.instance.saveAuth('valid-active-token', {'id': 100, 'name': 'Active User'});

    final client = _MockClient((request) async {
      if (request.url.path.contains('/me')) {
        return http.Response(
          jsonEncode({
            'id': 100,
            'name': 'Active User',
            'profile': {'phone': '+2348012345678'},
          }),
          200,
        );
      }
      return http.Response('{}', 200);
    });

    final authStore = AuthStore(AuthRepository.instance, client: client);

    await tester.pumpWidget(buildSplashWidget(authStore));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pumpAndSettle();

    expect(find.text('Home Screen'), findsOneWidget);
    expect(find.text('Login Screen'), findsNothing);
    expect(authStore.isLoggedIn, isTrue);
  });
}
