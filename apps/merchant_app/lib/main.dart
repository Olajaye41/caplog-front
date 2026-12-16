import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:provider/provider.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:core/auth_store.dart';
import 'package:core/auth_repository.dart';
import 'package:core/theme.dart';
import 'package:core/user_message.dart';
import 'routes.dart';
import 'providers/merchant_provider.dart';
import 'providers/order_queue_provider.dart';
import 'providers/incoming_order_notifier.dart';
import 'providers/item_schema_provider.dart';
import 'services/merchant_badge_store.dart';
import 'widgets/incoming_order_popup.dart';
import 'package:core/utils/fcm_utils.dart';
import 'firebase_options.dart';

final GlobalKey<NavigatorState> _merchantNavigatorKey =
    GlobalKey<NavigatorState>();

final FlutterLocalNotificationsPlugin _localNotifications =
    FlutterLocalNotificationsPlugin();

// ─── Background handler (top-level, outside any class) ───────────────────────
@pragma('vm:entry-point')
Future<void> _firebaseBackgroundHandler(RemoteMessage message) async {
  if (Firebase.apps.isEmpty) {
    await _initFirebase();
  }
  // Background messages are displayed by FCM automatically when the app is
  // killed; we just need to ensure Firebase is initialized.
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await dotenv.load(fileName: '.env', isOptional: true);
  await AuthRepository.instance.init();

  final authStore = AuthStore(AuthRepository.instance);
  AuthRepository.instance.setOnUnauthorized(() => authStore.logout());

  final firebaseReady = await _initFirebase();

  // Register background handler
  if (firebaseReady) {
    FirebaseMessaging.onBackgroundMessage(_firebaseBackgroundHandler);
  }

  if (firebaseReady) {
    await _initLocalNotifications();
  }
  await _initMessaging();

  // Register FCM token with backend
  unawaited(FcmUtils.registerToken());

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: authStore),
        ChangeNotifierProvider(create: (_) => MerchantBadgeStore()),
        ChangeNotifierProvider(create: (_) => ItemSchemaProvider()),
        ChangeNotifierProxyProvider<AuthStore, MerchantProvider>(
          create: (_) => MerchantProvider(''),
          update: (_, auth, prev) => MerchantProvider(auth.token ?? ''),
        ),
        ChangeNotifierProxyProvider2<AuthStore, MerchantBadgeStore, OrderQueueProvider>(
          create: (_) => OrderQueueProvider('', 0),
          update: (_, auth, badgeStore, prev) {
            final merchantId = auth.user?['merchant']?['id'] ?? 0;
            final provider =
                prev ?? OrderQueueProvider(auth.token ?? '', merchantId, badgeStore);
            provider.updateAuth(auth.token ?? '', merchantId, badgeStore);
            return provider;
          },
        ),
        ChangeNotifierProxyProvider<AuthStore, IncomingOrderNotifier>(
          create: (_) => IncomingOrderNotifier(),
          update: (_, auth, notifier) {
            notifier ??= IncomingOrderNotifier();
            final merchantId = auth.user?['merchant']?['id'];
            notifier.updateForMerchant(merchantId, auth.token);
            return notifier;
          },
        ),
      ],
      child: const MerchantRoot(),
    ),
  );
}

Future<bool> _initFirebase() async {
  if (Firebase.apps.isNotEmpty) return true;
  try {
    final options = FirebaseOptionsResolver.resolveForCurrentPlatform();
    if (options != null) {
      await Firebase.initializeApp(options: options);
    } else {
      if (kIsWeb || defaultTargetPlatform == TargetPlatform.iOS) {
        debugPrint('Missing or invalid Firebase options. Skipping Firebase.');
        return false;
      }
      await Firebase.initializeApp();
    }
    return true;
  } catch (error) {
    debugPrint('Firebase init failed; continuing without Firebase: $error');
    return false;
  }
}

Future<void> _initLocalNotifications() async {
  const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
  const iosInit = DarwinInitializationSettings(
    requestAlertPermission: false,
    requestBadgePermission: false,
    requestSoundPermission: false,
  );
  const initSettings =
      InitializationSettings(android: androidInit, iOS: iosInit);

  await _localNotifications.initialize(
    settings: initSettings,
    onDidReceiveNotificationResponse: _onNotificationResponse,
  );

  // High-importance channel with sound + vibration
  const channel = AndroidNotificationChannel(
    'merchant_channel',
    'Merchant Notifications',
    description: 'Incoming orders, updates, and alerts',
    importance: Importance.max,
    playSound: true,
    enableVibration: true,
    enableLights: true,
    ledColor: Color(0xFF048A33),
  );
  await _localNotifications
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(channel);
}

Map<String, dynamic>? _pendingInitialNotification;

void _consumePendingInitialNotification() {
  final pending = _pendingInitialNotification;
  _pendingInitialNotification = null;
  if (pending != null) {
    _handleNotificationData(pending);
  }
}

class _AppRouteObserver extends NavigatorObserver {
  final VoidCallback onMainRouteReady;
  _AppRouteObserver({required this.onMainRouteReady});

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    final name = route.settings.name;
    if (name != null && name != '/splash' && name != '/login') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        onMainRouteReady();
      });
    }
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    final name = newRoute?.settings.name;
    if (name != null && name != '/splash' && name != '/login') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        onMainRouteReady();
      });
    }
  }
}

Future<void> _initMessaging() async {
  if (Firebase.apps.isEmpty) return;

  // Save initial message to be routed once main authenticated route is mounted
  try {
    final initialMessage = await FirebaseMessaging.instance.getInitialMessage();
    if (initialMessage != null) {
      _pendingInitialNotification =
          Map<String, dynamic>.from(initialMessage.data);
    }
  } catch (e) {
    debugPrint('Error getting initial message: $e');
  }

  // Foreground messages
  FirebaseMessaging.onMessage.listen((message) {
    _showForegroundNotification(message);
    final ctx = _merchantNavigatorKey.currentContext;
    if (ctx != null) {
      ctx.read<IncomingOrderNotifier>().handlePush(message.data);
      ctx.read<MerchantBadgeStore>().incrementUnreadNotifications();
      if (message.data['type'] == 'new_merchant_order') {
        try {
          ctx.read<OrderQueueProvider>().refresh();
        } catch (_) {}
      }
    }
  });

  FirebaseMessaging.instance.onTokenRefresh.listen((newToken) {
    unawaited(FcmUtils.registerToken());
  });

  // User tapped a notification while the app was in background
  FirebaseMessaging.onMessageOpenedApp.listen(_routeFromMessage);
}

void _showForegroundNotification(RemoteMessage message) async {
  final notification = message.notification;
  final title =
      notification?.title ?? message.data['title'] ?? 'New notification';
  final body = notification?.body ?? message.data['body'] ?? '';
  final type = message.data['type']?.toString() ?? '';
  final isUrgentOrder =
      type == 'new_merchant_order' || type == 'order_urgent';

  final details = NotificationDetails(
    android: AndroidNotificationDetails(
      'merchant_channel',
      'Merchant Notifications',
      channelDescription: 'Incoming orders, updates, and alerts',
      importance: Importance.max,
      priority: Priority.max,
      playSound: true,
      enableVibration: true,
      enableLights: true,
      ledColor: const Color(0xFF048A33),
      icon: '@mipmap/ic_launcher',
      fullScreenIntent: isUrgentOrder,
    ),
    iOS: const DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    ),
  );

  final id = (notification?.hashCode ??
          message.messageId?.hashCode ??
          DateTime.now().millisecondsSinceEpoch) &
      0x7FFFFFFF;

  await _localNotifications.show(
    id: id,
    title: title,
    body: body,
    notificationDetails: details,
    payload: message.data.isNotEmpty ? jsonEncode(message.data) : null,
  );
}

void _onNotificationResponse(NotificationResponse response) {
  final payload = response.payload;
  if (payload == null || payload.isEmpty) return;
  try {
    final data = jsonDecode(payload) as Map<String, dynamic>;
    final navigator = _merchantNavigatorKey.currentState;
    if (navigator == null) {
      _pendingInitialNotification = data;
    } else {
      _handleNotificationData(data);
    }
  } catch (_) {}
}

void _routeFromMessage(RemoteMessage message) {
  final data = Map<String, dynamic>.from(message.data);
  final navigator = _merchantNavigatorKey.currentState;
  if (navigator == null) {
    _pendingInitialNotification = data;
  } else {
    _handleNotificationData(data);
  }
}

void _handleNotificationData(Map<String, dynamic> data) {
  final navigator = _merchantNavigatorKey.currentState;
  if (navigator == null) {
    _pendingInitialNotification = data;
    return;
  }

  final ctx = _merchantNavigatorKey.currentContext;
  final auth = ctx?.read<AuthStore>();
  if (auth != null && !auth.isLoggedIn) {
    navigator.pushNamedAndRemoveUntil('/login', (route) => false);
    return;
  }

  final type = data['type']?.toString() ?? '';

  if (type.contains('order')) {
    navigator.pushNamed('/orders');
  } else if (type.contains('earning') || type.contains('wallet')) {
    navigator.pushNamed('/earnings');
  } else {
    navigator.pushNamed('/notifications');
  }
}

class MerchantRoot extends StatefulWidget {
  const MerchantRoot({super.key});

  @override
  State<MerchantRoot> createState() => _MerchantRootState();
}

class _MerchantRootState extends State<MerchantRoot> {
  bool? _wasLoggedIn;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = context.watch<AuthStore>();
    // Re-register FCM token & request notification permissions whenever freshly logged in
    if (_wasLoggedIn != true && auth.isLoggedIn) {
      unawaited(FcmUtils.registerToken());
      unawaited(FcmUtils.requestNotificationPermissions());
    }
    _wasLoggedIn = auth.isLoggedIn;
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Merchant App',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.theme(),
      navigatorKey: _merchantNavigatorKey,
      navigatorObservers: [
        _AppRouteObserver(onMainRouteReady: _consumePendingInitialNotification),
      ],
      initialRoute: '/splash',
      routes: appRoutes,
      builder: (context, child) {
        final incomingOrder =
            context.watch<IncomingOrderNotifier>().incomingOrder;
        return Stack(
          children: [
            if (child != null) child,
            if (incomingOrder != null)
              IncomingOrderPopup(
                order: incomingOrder,
                onAccept: () {
                  context.read<IncomingOrderNotifier>().dismiss();
                  _merchantNavigatorKey.currentState
                      ?.pushNamed('/order-detail', arguments: incomingOrder);
                },
                onDecline: () async {
                  try {
                    await context
                        .read<OrderQueueProvider>()
                        .declineOrder(incomingOrder.id);
                    if (context.mounted) {
                      context.read<IncomingOrderNotifier>().dismiss();
                    }
                  } catch (error) {
                    final messengerContext =
                        _merchantNavigatorKey.currentContext;
                    if (messengerContext != null && messengerContext.mounted) {
                      ScaffoldMessenger.of(messengerContext).showSnackBar(
                        SnackBar(
                          content: Text(
                            userMessage(
                              error,
                              fallback: 'Unable to decline order. Please try again.',
                            ),
                          ),
                        ),
                      );
                    }
                  }
                },
              ),
          ],
        );
      },
    );
  }
}
