import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:provider/provider.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:core/auth_store.dart';
import 'package:core/auth_repository.dart';
import 'package:core/theme.dart';
import 'routes.dart';
import 'providers/merchant_provider.dart';
import 'providers/order_queue_provider.dart';
import 'providers/incoming_order_notifier.dart';
import 'services/merchant_badge_store.dart';
import 'widgets/incoming_order_popup.dart';
import 'package:core/utils/fcm_utils.dart';
import 'firebase_options.dart';

final GlobalKey<NavigatorState> _merchantNavigatorKey = GlobalKey<NavigatorState>();

final FlutterLocalNotificationsPlugin _localNotifications =
    FlutterLocalNotificationsPlugin();

// ─── Background handler (top-level, outside any class) ───────────────────────
@pragma('vm:entry-point')
Future<void> _firebaseBackgroundHandler(RemoteMessage message) async {
  if (Firebase.apps.isEmpty) {
    final options = FirebaseOptionsResolver.resolveForCurrentPlatform();
    if (options != null) {
      await Firebase.initializeApp(options: options);
    } else {
      await Firebase.initializeApp();
    }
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

  final options = FirebaseOptionsResolver.resolveForCurrentPlatform();
  if (options != null) {
    await Firebase.initializeApp(options: options);
  } else {
    await Firebase.initializeApp();
  }

  // Register background handler
  FirebaseMessaging.onBackgroundMessage(_firebaseBackgroundHandler);

  // Request notification permission & initialize local notifications
  await _ensureNotificationPermission();
  await _initLocalNotifications();
  await _initMessaging();
  
  // Register FCM token with backend
  unawaited(FcmUtils.registerToken());

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: authStore),
        ChangeNotifierProvider(create: (_) => MerchantBadgeStore()),
        ChangeNotifierProxyProvider<AuthStore, MerchantProvider>(
          create: (_) => MerchantProvider(''),
          update: (_, auth, prev) => MerchantProvider(auth.token ?? ''),
        ),
        ChangeNotifierProxyProvider<AuthStore, OrderQueueProvider>(
          create: (_) => OrderQueueProvider('', 0),
          update: (_, auth, prev) {
            final merchantId = auth.user?['merchant']?['id'] ?? 0;
            final provider = prev ?? OrderQueueProvider(auth.token ?? '', merchantId);
            provider.updateAuth(auth.token ?? '', merchantId);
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

Future<void> _ensureNotificationPermission() async {
  try {
    final status = await Permission.notification.status;
    if (status.isDenied) {
      await Permission.notification.request();
    }
  } catch (e) {
    debugPrint('Notification permission error: $e');
  }
}

Future<void> _initLocalNotifications() async {
  const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
  const iosInit = DarwinInitializationSettings(
    requestAlertPermission: true,
    requestBadgePermission: true,
    requestSoundPermission: true,
  );
  const initSettings = InitializationSettings(android: androidInit, iOS: iosInit);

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
      .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(channel);
}

Future<void> _initMessaging() async {
  if (Firebase.apps.isEmpty) return;

  await FirebaseMessaging.instance.requestPermission(
    alert: true,
    badge: true,
    sound: true,
  );

  // Handle message when app is opened from a terminated state
  final initialMessage = await FirebaseMessaging.instance.getInitialMessage();
  if (initialMessage != null) {
    // Wait a bit for the app to be ready
    Future.delayed(const Duration(seconds: 1), () {
      _handleNotificationData(Map<String, dynamic>.from(initialMessage.data));
    });
  }

  // Foreground messages
  FirebaseMessaging.onMessage.listen((message) {
    _showForegroundNotification(message);
  });

  FirebaseMessaging.instance.onTokenRefresh.listen((newToken) {
    unawaited(FcmUtils.registerToken());
  });

  // User tapped a notification while the app was in background
  FirebaseMessaging.onMessageOpenedApp.listen(_routeFromMessage);
}

void _showForegroundNotification(RemoteMessage message) async {
  final notification = message.notification;
  final title = notification?.title ?? message.data['title'] ?? 'New notification';
  final body  = notification?.body  ?? message.data['body']  ?? '';

  const details = NotificationDetails(
    android: AndroidNotificationDetails(
      'merchant_channel',
      'Merchant Notifications',
      channelDescription: 'Incoming orders, updates, and alerts',
      importance: Importance.max,
      priority: Priority.max,
      playSound: true,
      enableVibration: true,
      enableLights: true,
      ledColor: Color(0xFF048A33),
      icon: '@mipmap/ic_launcher',
      fullScreenIntent: true,
    ),
    iOS: DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    ),
  );

  await _localNotifications.show(
    id: notification.hashCode,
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
    _handleNotificationData(data);
  } catch (_) {}
}

void _routeFromMessage(RemoteMessage message) {
  _handleNotificationData(Map<String, dynamic>.from(message.data));
}

void _handleNotificationData(Map<String, dynamic> data) {
  final navigator = _merchantNavigatorKey.currentState;
  if (navigator == null) {
    // Retry in 500ms if navigator is not ready
    Future.delayed(const Duration(milliseconds: 500), () => _handleNotificationData(data));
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
  void initState() {
    super.initState();
    _subscribeToPushes();
  }

  void _subscribeToPushes() {
    FirebaseMessaging.onMessage.listen((message) {
      if (!mounted) return;
      context.read<IncomingOrderNotifier>().handlePush(message.data);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = context.watch<AuthStore>();
    // Re-register FCM token whenever the merchant freshly logs in
    if (_wasLoggedIn != true && auth.isLoggedIn) {
      unawaited(FcmUtils.registerToken());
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
      initialRoute: '/splash',
      routes: appRoutes,
      builder: (context, child) {
        final incomingOrder = context.watch<IncomingOrderNotifier>().incomingOrder;
        return Stack(
          children: [
            if (child != null) child,
            if (incomingOrder != null)
              IncomingOrderPopup(
                order: incomingOrder,
                onAccept: () {
                  context.read<IncomingOrderNotifier>().dismiss();
                  _merchantNavigatorKey.currentState?.pushNamed('/order-detail', arguments: incomingOrder);
                },
                onDecline: () {
                  context.read<IncomingOrderNotifier>().dismiss();
                  context.read<OrderQueueProvider>().declineOrder(incomingOrder.id);
                },
              ),
          ],
        );
      },
    );
  }
}
