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
import 'package:core/services/ringtone_service.dart';
import 'package:core/user_message.dart';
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
import 'services/rider_badge_store.dart';
import 'providers/incoming_offer_notifier.dart';

final GlobalKey<NavigatorState> _riderNavigatorKey =
    GlobalKey<NavigatorState>();
RemoteMessage? _initialRemoteMessage;
String? _initialLocalNotificationPayload;

const _defaultNotificationChannelId = 'default_channel';
const _rideRequestNotificationChannelId = 'ride_request_channel';
const _rideRequestNotificationSound = 'ride_request';
const _incomingCallNotificationChannelId = 'incoming_call_channel';
const _incomingCallNotificationSound = 'marimba_ringtone';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await dotenv.load(fileName: '.env', isOptional: true);
  await AuthRepository.instance.init();
  final authStore = AuthStore(AuthRepository.instance);
  AuthRepository.instance.setOnUnauthorized(() {
    authStore.logout();
  });
  final firebaseReady = await _initFirebase();
  if (!kIsWeb) {
    await VoiceService.instance.init();
    if (firebaseReady) {
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
      await initLocalNotifications();
    }
  }
  await _initMessaging();
  // Register the device FCM token with backend (runs after login check)
  unawaited(FcmUtils.registerToken());
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: authStore),
        ChangeNotifierProvider(create: (_) => RiderBadgeStore()),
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
          create: (_) => LocationBroadcastService(),
          lazy: false, // Force eager initialization
          update: (_, auth, service) {
            service ??= LocationBroadcastService();
            final rider = safeMap(auth.user?['driver']);
            final isActive = rider['active'] == true;
            service.updateState(
              token: auth.token,
              isActive: isActive,
            );
            return service;
          },
        ),
        ChangeNotifierProvider(create: (_) => IncomingOfferNotifier()),
      ],
      child: const RiderRoot(),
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

Map<String, dynamic>? _pendingInitialNotification;

void _consumePendingInitialNotification() {
  final pending = _pendingInitialNotification;
  _pendingInitialNotification = null;
  if (pending != null) {
    _routeNotification(pending);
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

Future<void> ensureNotificationPermission() async {
  await FcmUtils.requestNotificationPermissions();
}

Future<void> initLocalNotifications() async {
  const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
  const iosInit = DarwinInitializationSettings(
    requestAlertPermission: false,
    requestBadgePermission: false,
    requestSoundPermission: false,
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
    'Rider Notifications',
    description: 'Delivery offers, updates, and alerts',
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
    'Delivery Requests',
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
    _initialRemoteMessage = await messaging.getInitialMessage();
  } catch (e) {
    debugPrint('Error getting initial message: $e');
  }

  FirebaseMessaging.onMessageOpenedApp.listen(_handlePush);
  FirebaseMessaging.onMessage.listen((message) {
    final type = message.data['type']?.toString();
    if (type != 'incoming_call') {
      _showForegroundNotification(message);
    }
    _handlePush(message, userInitiated: false);
  });

  // Register/refresh FCM token with backend whenever it changes
  FirebaseMessaging.instance.onTokenRefresh.listen((newToken) {
    unawaited(FcmUtils.registerToken());
  });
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

class RiderRoot extends StatefulWidget {
  const RiderRoot({super.key});

  @override
  State<RiderRoot> createState() => _RiderRootState();
}

class _RiderRootState extends State<RiderRoot> {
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
    final auth = context.watch<AuthStore>();

    // Redirect to login ONLY if they were previously logged in and just logged out
    if (_wasLoggedIn == true && !auth.isLoggedIn) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _riderNavigatorKey.currentState
            ?.pushNamedAndRemoveUntil('/login', (route) => false);
      });
    }
    _wasLoggedIn = auth.isLoggedIn;

    return MaterialApp(
      title: 'Rider',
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
      navigatorKey: _riderNavigatorKey,
      navigatorObservers: [
        _AppRouteObserver(onMainRouteReady: _consumePendingInitialNotification),
      ],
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
                      _acceptRiderIncomingCall(context, incomingCall),
                  onDecline: () =>
                      _declineRiderIncomingCall(context, incomingCall),
                ),
              ),
          ],
        );
      },
    );
  }
}

Future<void> _acceptRiderIncomingCall(
    BuildContext context, IncomingCallData incomingCall) async {
  RingtoneService.stop();
  context.read<IncomingCallNotifier>().dismiss();
  await _requestRiderCallToken(context, incomingCall);
  final navigator = _riderNavigatorKey.currentState;
  if (navigator == null) return;
  navigator.push(
    MaterialPageRoute(
      builder: (navContext) => CallScreen(
        peerName: incomingCall.callerName,
        title: 'Incoming call',
        subtitle: incomingCall.subtitle,
        rideId: incomingCall.rideId,
        callId: incomingCall.callId,
        initialStatus: CallLifecycleStatus.connecting,
        onCallEnded: (status) => _sendCallEnd(navContext, incomingCall, status),
      ),
    ),
  );
}

void _declineRiderIncomingCall(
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

Future<void> _requestRiderCallToken(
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
      SnackBar(
        content: Text(
          userMessage(error, fallback: 'Unable to join call. Please try again.'),
        ),
      ),
    );
  }
}

void _handlePush(RemoteMessage message, {bool userInitiated = true}) {
  final data = safeMap(message.data);
  final ctx = _riderNavigatorKey.currentContext;

  if (data['type'] == 'incoming_call') {
    if (ctx != null) {
      RingtoneService.start();
      final notifier = ctx.read<IncomingCallNotifier>();
      notifier.handlePush(data);
    }
  }

  if (data['type'] == 'call_canceled' ||
      data['type'] == 'call_ended' ||
      data['type'] == 'call_declined') {
    RingtoneService.stop();
    if (ctx != null) {
      final notifier = ctx.read<IncomingCallNotifier>();
      notifier.dismiss();
    }
    return;
  }

  if (data['type'] == 'ride_offer' ||
      data['type'] == 'ride_cancelled' ||
      data['type'] == 'ride_accepted') {
    if (data['type'] == 'ride_offer') {
      if (ctx != null) {
        RingtoneService.start();
      }
    } else {
      RingtoneService.stop();
    }
    if (ctx != null) {
      final notifier = ctx.read<IncomingOfferNotifier>();
      notifier.handlePush(data);
    }
  }

  if (!userInitiated && ctx != null) {
    final badgeStore = ctx.read<RiderBadgeStore>();
    badgeStore.incrementUnreadNotifications();
  }
  if (userInitiated) {
    _routeNotification(safeMap(data));
  }
}

Future<void> _showForegroundNotification(RemoteMessage message) async {
  if (kIsWeb) return;
  final notification = message.notification;
  final details = _notificationDetailsFor(message);
  final id = (notification?.hashCode ??
          message.messageId?.hashCode ??
          DateTime.now().millisecondsSinceEpoch) &
      0x7FFFFFFF;
  await _localNotifications.show(
    id: id,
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
          ? 'Delivery Requests'
          : 'Rider Notifications';
  final androidChannelDescription = isIncomingCall
      ? 'Voice call ringing alerts'
      : isRideOffer
          ? 'New delivery request alerts'
          : 'Delivery offers, updates, and alerts';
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
          ? 'marimba_ringtone.mp3'
          : isRideOffer
              ? 'ride_request.wav'
              : null,
    ),
  );
}

void _processInitialLaunchActions() {
  final initialRemote = _initialRemoteMessage;
  final initialPayload = _initialLocalNotificationPayload;
  _initialRemoteMessage = null;
  _initialLocalNotificationPayload = null;
  if (initialRemote != null) {
    _pendingInitialNotification = safeMap(initialRemote.data);
  } else if (initialPayload != null) {
    try {
      final decoded = jsonDecode(initialPayload);
      _pendingInitialNotification = safeMap(decoded);
    } catch (_) {}
  }
}

void _onLocalNotificationResponse(NotificationResponse response) {
  final payload = response.payload;
  if (payload == null || payload.isEmpty) return;
  _handleLocalNotificationPayload(payload);
}

void _handleLocalNotificationPayload(String payload) {
  try {
    final decoded = jsonDecode(payload);
    final data = safeMap(decoded);
    final navigator = _riderNavigatorKey.currentState;
    if (navigator == null) {
      _pendingInitialNotification = data;
    } else {
      _routeNotification(data);
    }
  } catch (_) {
    // Ignore malformed payloads
  }
}

enum _NotificationTarget { chat, ride, wallet, notifications }

void _routeNotification(Map<String, dynamic> data) {
  final navigator = _riderNavigatorKey.currentState;
  if (navigator == null) {
    _pendingInitialNotification = data;
    return;
  }
  final ctx = _riderNavigatorKey.currentContext;
  final auth = ctx?.read<AuthStore>();
  if (auth != null && !auth.isLoggedIn) {
    navigator.pushNamedAndRemoveUntil('/login', (route) => false);
    return;
  }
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
          'Customer';
      navigator.push(
        MaterialPageRoute(
          builder: (_) => MessagingScreen(
            rideId: rideId,
            role: 'driver',
            peerName: peerName,
            peerTitle: data['peer_title']?.toString() ?? 'Your Customer',
            onSendMessage: (message) => _sendRiderMessage(rideId, message),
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

Future<void> _sendRiderMessage(String rideId, String message) async {
  final ctx = _riderNavigatorKey.currentContext;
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
