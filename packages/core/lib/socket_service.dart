import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:pusher_channels_flutter/pusher_channels_flutter.dart';

import 'core_env.dart';
import 'utils/safe_map.dart';

typedef EventHandler = void Function(String event, Map<String, dynamic> data);

class SocketService {
  static final SocketService I = SocketService._();
  SocketService._();

  final _pusher = PusherChannelsFlutter.getInstance();
  bool _connected = false;
  bool _connecting = false;
  Completer<void>? _connectionReady;
  String? _authToken;
  static const _connectionTimeout = Duration(seconds: 15);

  void _log(String message) {
    debugPrint('SocketService: $message');
  }

  String get _authBaseUrl {
    const suffix = '/api';
    if (CoreEnv.apiBase.endsWith(suffix)) {
      return CoreEnv.apiBase
          .substring(0, CoreEnv.apiBase.length - suffix.length);
    }
    return CoreEnv.apiBase;
  }

  Future<void> setAuthToken(String? token) async {
    _authToken = token;
    if (_connected || _connecting) {
      // Force reconnect so private channel auth uses the latest token
      _connected = false;
      _connecting = false;
      _completeConnectionError(StateError('Authentication token changed'));
      _connectionReady = null;
      await _pusher.disconnect();
    }
  }

  Future<void> init() async {
    if (_connected) return;
    if (_connecting) {
      await _connectionReady?.future;
      return;
    }
    _connecting = true;
    _connectionReady = Completer<void>();

    await _pusher.init(
      apiKey: CoreEnv.pusherKey,
      cluster: CoreEnv.pusherCluster,
      authEndpoint: '$_authBaseUrl/broadcasting/auth',
      onAuthorizer: (channelName, socketId, options) async {
        try {
          final token = _authToken;
          final res = await http
              .post(
                Uri.parse('$_authBaseUrl/broadcasting/auth'),
                headers: {
                  'Content-Type': 'application/json',
                  'Accept': 'application/json',
                  if (token != null && token.isNotEmpty)
                    'Authorization': 'Bearer $token',
                },
                body: jsonEncode({
                  'channel_name': channelName,
                  'socket_id': socketId,
                }),
              )
              .timeout(_connectionTimeout);

          _log('Pusher auth response: ${res.statusCode}');
          final decoded = jsonDecode(res.body);
          return safeMap(decoded);
        } catch (e, st) {
          _log('Pusher auth failed: $e');
          _log(st.toString());
          rethrow;
        }
      },
      onConnectionStateChange: (currentState, previousState) {
        _log('Pusher state: $previousState -> $currentState');
        if (currentState == "CONNECTED") {
          _connected = true;
          _connecting = false;
          if (_connectionReady != null && !_connectionReady!.isCompleted) {
            _connectionReady!.complete();
          }
        }
        if (currentState == "DISCONNECTED" || currentState == "DISCONNECTING") {
          _connected = false;
        }
      },
      onError: (message, code, exception) {
        _log('Pusher error: $message $code $exception');
        _completeConnectionError(StateError('Pusher connection failed'));
      },
    );

    await _pusher.connect();
    try {
      await _connectionReady!.future.timeout(_connectionTimeout);
    } catch (error, stack) {
      _completeConnectionError(error, stack);
      rethrow;
    }
  }

  final Map<String, Set<EventHandler>> _privateListeners = {};

  Future<void> subscribePrivate(String channel, EventHandler onEvent) async {
    final listeners =
        _privateListeners.putIfAbsent(channel, () => <EventHandler>{});
    final wasEmpty = listeners.isEmpty;
    listeners.add(onEvent);

    if (!wasEmpty) {
      // Channel is already subscribed; additional listener registered.
      return;
    }

    await init();
    await _connectionReady?.future;
    await _pusher.subscribe(
      channelName: 'private-$channel',
      onEvent: (e) {
        try {
          Map<String, dynamic> payload = {};
          final raw = e.data;

          if (raw is String && raw.isNotEmpty) {
            final decoded = jsonDecode(raw);
            payload = safeMap(decoded);
          } else if (raw is Map) {
            payload = safeMap(raw);
          }

          _log('Pusher event received: ${e.eventName}');

          final currentListeners = _privateListeners[channel];
          if (currentListeners != null) {
            for (final listener in List<EventHandler>.from(currentListeners)) {
              listener(e.eventName ?? '', payload);
            }
          }
        } catch (error, st) {
          _log('SocketService: failed to parse event: $error');
          _log(st.toString());
        }
      },
    );
  }

  Future<void> unsubscribePrivate(String channel,
      [EventHandler? onEvent]) async {
    if (onEvent != null) {
      _privateListeners[channel]?.remove(onEvent);
      if ((_privateListeners[channel]?.isNotEmpty) ?? false) {
        return;
      }
    }
    _privateListeners.remove(channel);

    if (!_connected) return;
    try {
      await _pusher.unsubscribe(channelName: 'private-$channel');
    } catch (error, st) {
      _log('Failed to unsubscribe $channel: $error');
      _log(st.toString());
    }
  }

  void _completeConnectionError(Object error, [StackTrace? stack]) {
    _connected = false;
    _connecting = false;
    final completer = _connectionReady;
    if (completer != null && !completer.isCompleted) {
      completer.completeError(error, stack);
    }
  }
}
