import 'dart:async';
import 'dart:convert';

import 'package:core/theme.dart';
import 'package:core/auth_store.dart';
import 'package:core/auth_repository.dart';
import 'package:core/config.dart';
import 'package:core/api_client.dart';
import 'package:core/call_state.dart';
import 'package:core/screens/contact_screens.dart';
import 'package:core/screens/incoming_call_popup.dart';
import 'package:core/voice/voice_service.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:provider/provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:core/utils/safe_map.dart';
import 'package:core/utils/fcm_utils.dart';
import 'firebase_options.dart';
import 'routes.dart';
import 'services/location_broadcast_service.dart';
import 'services/driver_badge_store.dart';
import 'providers/incoming_offer_notifier.dart';

final GlobalKey<NavigatorState> _driverNavigatorKey =
    GlobalKey<NavigatorState>();
RemoteMessage? _initialRemoteMessage;
String? _initialLocalNotificationPayload;

const _defaultNotificationChannelId = 'default_channel';
const _rideRequestNotificationChannelId = 'ride_request_channel';
const _rideRequestNotificationSound = 'ride_request';
const _incomingCallNotificationChannelId = 'incoming_call_channel';
const _incomingCallNotificationSound = 'incoming_call';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await dotenv.load(fileName: '.env', isOptional: true);
  await AuthRepository.instance.init();
  final authStore = AuthStore(AuthRepository.instance);
  AuthRepository.instance.setOnUnauthorized(() {
    authStore.logout();
  });
  await _initFirebase();
  if (!kIsWeb) {
    await VoiceService.instance.init();
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
    await ensureNotificationPermission();
    await initLocalNotifications();
  }
  await _initMessaging();
  // Register the device FCM token with backend (runs after login check)
  unawaited(FcmUtils.registerToken());
  print('🎯 MAIN: About to create MultiProvider with LocationBroadcastService');
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: authStore),
        ChangeNotifierProvider(create: (_) => DriverBadgeStore()),
        ChangeNotifierProxyProvider<AuthStore, IncomingCallNotifier>(
          create: (_) => IncomingCallNotifier(),
          update: (_, auth, notifier) {
            notifier ??= IncomingCallNotifier();
            final userId = auth.user?['id']?.toString();
            notifier.updateForRole('driver', userId, auth.token);
            return notifier;
          },
        ),
        ChangeNotifierProxyProvider<AuthStore, LocationBroadcastService>(
          create: (_) {
            print(
                '🎯 Provider create callback called for LocationBroadcastService');
            return LocationBroadcastService();
          },
          lazy: false, // Force eager initialization
          update: (_, auth, service) {
            print(
                '🎯 Provider update callback called for LocationBroadcastService');
            service ??= LocationBroadcastService();
            service.updateAuth(auth.token);
            return service;
          },
        ),
        ChangeNotifierProvider(create: (_) => IncomingOfferNotifier()),
      ],
      child: const DriverRoot(),
    ),
  );
  _processInitialLaunchActions();
}

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  if (Firebase.apps.isEmpty) {
    await _initFirebase();
  }
  _handlePush(message, userInitiated: false);
}

final FlutterLocalNotificationsPlugin _localNotifications =
    FlutterLocalNotificationsPlugin();

Future<void> ensureNotificationPermission() async {
  try {
    final status = await Permission.notification.status;
    if (status.isDenied) {
      await Permission.notification.request();
    } else if (status.isPermanentlyDenied) {
      debugPrint('Notification permission permanently denied.');
    }
  } catch (e) {
    debugPrint('Error checking notification permission: $e');
  }
}

Future<void> initLocalNotifications() async {
  const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
  const iosInit = DarwinInitializationSettings(
    requestAlertPermission: true,
    requestBadgePermission: true,
    requestSoundPermission: true,
  );
  const initSettings = InitializationSettings(
    android: androidInit,
    iOS: iosInit,
  );
  final launchDetails =
      await _localNotifications.getNotificationAppLaunchDetails();
  if (launchDetails?.didNotificationLaunchApp == true) {
    _initialLocalNotificationPayload =
        launchDetails?.notificationResponse?.payload;
  }
  await _localNotifications.initialize(
    settings: initSettings,
    onDidReceiveNotificationResponse: _onLocalNotificationResponse,
  );

  const channel = AndroidNotificationChannel(
    _defaultNotificationChannelId,
    'Driver Notifications',
    description: 'Ride offers, updates, and alerts',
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

  const rideRequestChannel = AndroidNotificationChannel(
    _rideRequestNotificationChannelId,
    'Ride Requests',
    description: 'New delivery request alerts',
    importance: Importance.max,
    playSound: true,
    sound: RawResourceAndroidNotificationSound(_rideRequestNotificationSound),
    enableVibration: true,
    enableLights: true,
    ledColor: Color(0xFF048A33),
  );
  await _localNotifications
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(rideRequestChannel);

  const incomingCallChannel = AndroidNotificationChannel(
    _incomingCallNotificationChannelId,
    'Incoming Calls',
    description: 'Voice call ringing alerts',
    importance: Importance.max,
    playSound: true,
    sound: RawResourceAndroidNotificationSound(_incomingCallNotificationSound),
    enableVibration: true,
    enableLights: true,
    ledColor: Color(0xFF048A33),
  );
  await _localNotifications
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(incomingCallChannel);
}

Future<void> _initMessaging() async {
  if (Firebase.apps.isEmpty) return;

  if (kIsWeb) {
    final supported = await FirebaseMessaging.instance.isSupported();
    if (!supported) return;
  }

  final messaging = FirebaseMessaging.instance;

  try {
    // Request permission from Firebase Messaging.
    // On some platforms (like Web), if permission is "blocked", this may throw [firebase_messaging/permission-blocked].
    await messaging.requestPermission(
      alert: true,
      announcement: false,
      badge: true,
      carPlay: false,
      criticalAlert: false,
      provisional: false,
      sound: true,
    );
  } catch (e) {
    debugPrint('Firebase Messaging permission request failed: $e');
    // Gracefully continue; the app can still function without notifications.
  }

  try {
    _initialRemoteMessage = await messaging.getInitialMessage();
  } catch (e) {
    debugPrint('Error getting initial message: $e');
  }

  FirebaseMessaging.onMessageOpenedApp.listen(_handlePush);
  FirebaseMessaging.onMessage.listen((message) {
    _showForegroundNotification(message);
    _handlePush(message, userInitiated: false);
  });

  // Register/refresh FCM token with backend whenever it changes
  FirebaseMessaging.instance.onTokenRefresh.listen((newToken) {
    unawaited(FcmUtils.registerToken());
  });
}

Future<void> _initFirebase() async {
  if (Firebase.apps.isNotEmpty) return;
  final options = FirebaseOptionsResolver.resolveForCurrentPlatform();
  if (options != null) {
    await Firebase.initializeApp(options: options);
  } else {
    if (kIsWeb) {
      debugPrint('Firebase web options missing; skipping Firebase init.');
      return;
    }
    await Firebase.initializeApp();
  }
}

class DriverRoot extends StatefulWidget {
  const DriverRoot({super.key});

  @override
  State<DriverRoot> createState() => _DriverRootState();
}

class _DriverRootState extends State<DriverRoot> {
  bool? _wasLoggedIn;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = context.watch<AuthStore>();
    // Re-register FCM token whenever the driver freshly logs in
    if (_wasLoggedIn != true && auth.isLoggedIn) {
      unawaited(FcmUtils.registerToken());
    }
    _wasLoggedIn = auth.isLoggedIn;
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthStore>();

    // Redirect to login ONLY if they were previously logged in and just logged out
    if (_wasLoggedIn == true && !auth.isLoggedIn) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _driverNavigatorKey.currentState
            ?.pushNamedAndRemoveUntil('/login', (route) => false);
      });
    }
    _wasLoggedIn = auth.isLoggedIn;

    return MaterialApp(
      title: 'Driver',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.theme().copyWith(
        scaffoldBackgroundColor: AppTheme.surfaceSubtle,
        cardTheme: CardThemeData(
          color: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.rLg),
            side: const BorderSide(color: AppTheme.border, width: 0.5),
          ),
        ),
      ),
      routes: appRoutes,
      navigatorKey: _driverNavigatorKey,
      initialRoute: '/splash',
      builder: (context, child) {
        final incomingCall = context.watch<IncomingCallNotifier>().incomingCall;
        return Stack(
          children: [
            if (child != null) child,
            if (incomingCall != null)
              Positioned.fill(
                child: IncomingCallPopup(
                  call: incomingCall,
                  onAccept: () =>
                      _acceptDriverIncomingCall(context, incomingCall),
                  onDecline: () =>
                      _declineDriverIncomingCall(context, incomingCall),
                ),
              ),
          ],
        );
      },
    );
  }
}

Future<void> _acceptDriverIncomingCall(
    BuildContext context, IncomingCallData incomingCall) async {
  context.read<IncomingCallNotifier>().dismiss();
  await _requestDriverCallToken(context, incomingCall);
  final navigator = _driverNavigatorKey.currentState;
  if (navigator == null) return;
  navigator.push(
    MaterialPageRoute(
      builder: (navContext) => CallScreen(
        peerName: incomingCall.callerName,
        title: 'Incoming call',
        subtitle: incomingCall.subtitle,
        rideId: incomingCall.rideId,
        callId: incomingCall.callId,
        initialStatus: CallLifecycleStatus.ringing,
        onCallEnded: (status) => _sendCallEnd(navContext, incomingCall, status),
      ),
    ),
  );
}

void _declineDriverIncomingCall(
    BuildContext context, IncomingCallData incomingCall) {
  context.read<IncomingCallNotifier>().dismiss();
  unawaited(VoiceService.instance.hangUp());
  _postCallUpdate(context, incomingCall, '/communications/call/decline');
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text('Declined call from ${incomingCall.callerName}')),
  );
}

Future<void> _sendCallEnd(BuildContext context, IncomingCallData incomingCall,
    CallLifecycleStatus status) async {
  final path = status == CallLifecycleStatus.connected
      ? '/communications/call/end'
      : '/communications/call/cancel';
  await _postCallUpdate(context, incomingCall, path);
}

Future<void> _postCallUpdate(
    BuildContext context, IncomingCallData incomingCall, String path) async {
  final token = context.read<AuthStore>().token;
  if (token == null) return;
  try {
    final api = ApiClient(baseUrl: CoreConfig.apiBase, authToken: token);
    await api.post(path, {
      'ride_id': incomingCall.rideId,
      'call_id': incomingCall.callId,
    });
  } catch (_) {
    // best-effort
  }
}

Future<void> _requestDriverCallToken(
    BuildContext context, IncomingCallData incomingCall) async {
  final messenger = ScaffoldMessenger.of(context);
  final token = context.read<AuthStore>().token;
  if (token == null) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Authentication required to answer call')),
    );
    return;
  }
  try {
    final api = ApiClient(
      baseUrl: CoreConfig.apiBase,
      authToken: token,
    );
    final response = await api.post('/communications/token', {
      'ride_id': incomingCall.rideId,
    });
    final channel = response['channel']?.toString();
    final tokenValue = response['token']?.toString();
    final uid = _parseUid(response['uid']);
    if (tokenValue != null && channel != null) {
      await VoiceService.instance.joinChannel(
        channel: channel,
        uid: uid,
        token: tokenValue,
      );
    }
    messenger.showSnackBar(
      SnackBar(
        content: Text('Voice token granted for ${incomingCall.callerName}'),
      ),
    );
  } catch (error) {
    messenger.showSnackBar(
      SnackBar(content: Text('Unable to join call: $error')),
    );
  }
}

void _handlePush(RemoteMessage message, {bool userInitiated = true}) {
  final data = safeMap(message.data);

  if (data['type'] == 'incoming_call') {
    final notifier =
        _driverNavigatorKey.currentContext?.read<IncomingCallNotifier>();
    notifier?.handlePush(data);
  }

  if (data['type'] == 'call_canceled' ||
      data['type'] == 'call_ended' ||
      data['type'] == 'call_declined') {
    final notifier =
        _driverNavigatorKey.currentContext?.read<IncomingCallNotifier>();
    notifier?.dismiss();
    return;
  }

  if (data['type'] == 'ride_offer' ||
      data['type'] == 'ride_cancelled' ||
      data['type'] == 'ride_accepted') {
    final notifier =
        _driverNavigatorKey.currentContext?.read<IncomingOfferNotifier>();
    notifier?.handlePush(data);
  }

  if (!userInitiated) {
    final badgeStore =
        _driverNavigatorKey.currentContext?.read<DriverBadgeStore>();
    badgeStore?.incrementUnreadNotifications();
  }
  if (userInitiated) {
    _routeNotification(safeMap(data));
  }
}

Future<void> _showForegroundNotification(RemoteMessage message) async {
  if (kIsWeb) return;
  final notification = message.notification;
  final details = _notificationDetailsFor(message);
  await _localNotifications.show(
    id: notification.hashCode,
    title: notification?.title ?? message.data['title'],
    body: notification?.body ?? message.data['body'],
    notificationDetails: details,
    payload: message.data.isNotEmpty ? jsonEncode(message.data) : null,
  );
}

NotificationDetails _notificationDetailsFor(RemoteMessage message) {
  final type = message.data['type']?.toString();
  final isRideOffer = type == 'ride_offer';
  final isIncomingCall = type == 'incoming_call';
  final androidChannelId = isIncomingCall
      ? _incomingCallNotificationChannelId
      : isRideOffer
          ? _rideRequestNotificationChannelId
          : _defaultNotificationChannelId;
  final androidChannelName = isIncomingCall
      ? 'Incoming Calls'
      : isRideOffer
          ? 'Ride Requests'
          : 'Driver Notifications';
  final androidChannelDescription = isIncomingCall
      ? 'Voice call ringing alerts'
      : isRideOffer
          ? 'New delivery request alerts'
          : 'Ride offers, updates, and alerts';
  return NotificationDetails(
    android: AndroidNotificationDetails(
      androidChannelId,
      androidChannelName,
      channelDescription: androidChannelDescription,
      importance: Importance.max,
      priority: Priority.max,
      playSound: true,
      sound: isIncomingCall
          ? const RawResourceAndroidNotificationSound(
              _incomingCallNotificationSound,
            )
          : isRideOffer
              ? const RawResourceAndroidNotificationSound(
                  _rideRequestNotificationSound,
                )
              : null,
      enableVibration: true,
      enableLights: true,
      ledColor: const Color(0xFF048A33),
      icon: '@mipmap/ic_launcher',
      fullScreenIntent: isIncomingCall,
    ),
    iOS: DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
      sound: isIncomingCall
          ? 'incoming_call.wav'
          : isRideOffer
              ? 'ride_request.wav'
              : null,
    ),
  );
}

void _processInitialLaunchActions() {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    final initialRemote = _initialRemoteMessage;
    final initialPayload = _initialLocalNotificationPayload;
    _initialRemoteMessage = null;
    _initialLocalNotificationPayload = null;
    if (initialRemote != null) {
      _handlePush(initialRemote);
    }
    if (initialPayload != null) {
      _handleLocalNotificationPayload(initialPayload);
    }
  });
}

void _onLocalNotificationResponse(NotificationResponse response) {
  final payload = response.payload;
  if (payload == null || payload.isEmpty) return;
  _handleLocalNotificationPayload(payload);
}

void _handleLocalNotificationPayload(String payload) {
  try {
    final decoded = jsonDecode(payload);
    _routeNotification(safeMap(decoded));
  } catch (_) {
    // Ignore malformed payloads
  }
}

enum _NotificationTarget { chat, ride, wallet, notifications }

void _routeNotification(Map<String, dynamic> data) {
  final navigator = _driverNavigatorKey.currentState;
  if (navigator == null) return;
  if (data['type']?.toString() == 'ride_offer') {
    navigator.pushNamed('/dashboard', arguments: data);
    return;
  }
  final target = _inferTarget(data);
  if (target == _NotificationTarget.chat) {
    final rideId = _readRideId(data);
    if (rideId != null) {
      final peerName = _readString(data['sender_name']) ??
          _readString(data['passenger_name']) ??
          'Passenger';
      navigator.push(
        MaterialPageRoute(
          builder: (_) => MessagingScreen(
            rideId: rideId,
            role: 'driver',
            peerName: peerName,
            peerTitle: data['peer_title']?.toString() ?? 'Your Passenger',
            onSendMessage: (message) => _sendDriverMessage(rideId, message),
          ),
        ),
      );
      return;
    }
  }
  if (target == _NotificationTarget.ride) {
    final rideId = _readRideId(data);
    if (rideId != null) {
      navigator.pushNamed('/nav', arguments: {
        'ride': {'id': rideId, 'passenger': data['passenger']},
        'passenger': data['passenger'],
      });
      return;
    }
  }
  if (target == _NotificationTarget.wallet) {
    navigator.pushNamed('/wallet');
    return;
  }
  navigator.pushNamed('/notifications');
}

Future<void> _sendDriverMessage(String rideId, String message) async {
  final ctx = _driverNavigatorKey.currentContext;
  if (ctx == null) return;
  final token = ctx.read<AuthStore>().token;
  if (token == null) return;
  final api = ApiClient(baseUrl: CoreConfig.apiBase, authToken: token);
  await api.post('/communications/message', {
    'ride_id': rideId,
    'message': message,
    'target': 'passenger',
  });
}

_NotificationTarget _inferTarget(Map<String, dynamic> data) {
  final candidates = [
    data['screen'],
    data['route'],
    data['target'],
    data['category'],
    data['topic'],
    data['type'],
  ].whereType<Object>().map((e) => e.toString().toLowerCase()).toList();
  for (final entry in candidates) {
    if (entry.contains('message') || entry.contains('chat')) {
      return _NotificationTarget.chat;
    }
    if (entry.contains('ride') ||
        entry.contains('trip') ||
        entry.contains('booking')) {
      return _NotificationTarget.ride;
    }
    if (entry.contains('wallet') || entry.contains('payment')) {
      return _NotificationTarget.wallet;
    }
  }
  final rideId = _readRideId(data);
  if (rideId != null) {
    return _NotificationTarget.ride;
  }
  return _NotificationTarget.notifications;
}

String? _readRideId(Map<String, dynamic> data) {
  final direct = data['ride_id'] ?? data['rideId'];
  final rideMap = data['ride'];
  if (direct is String && direct.isNotEmpty) return direct;
  if (direct is num) return direct.toString();
  if (rideMap is Map) {
    final nested = rideMap['id'];
    if (nested is String && nested.isNotEmpty) return nested;
    if (nested is num) return nested.toString();
  }
  return null;
}

String? _readString(dynamic value) {
  if (value is String && value.isNotEmpty) return value;
  if (value is num) return value.toString();
  return null;
}

int _parseUid(dynamic value) {
  if (value is int) return value;
  if (value is String) {
    final parsed = int.tryParse(value);
    if (parsed != null) return parsed;
  }
  return 0;
}
