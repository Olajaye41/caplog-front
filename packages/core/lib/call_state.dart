import 'dart:async';

import 'package:flutter/foundation.dart';

import 'socket_service.dart';

class IncomingCallData {
  const IncomingCallData({
    required this.callId,
    required this.rideId,
    required this.callerName,
    required this.callerRole,
    this.targetRole,
  });

  final String callId;
  final String rideId;
  final String callerName;
  final String callerRole;
  final String? targetRole;

  String get roleLabel {
    final normalizedRole = callerRole.toLowerCase();
    if (normalizedRole.contains('driver')) {
      return 'Driver';
    }
    if (normalizedRole.contains('passenger')) {
      return 'Passenger';
    }
    return callerRole.isNotEmpty ? callerRole : 'Caller';
  }

  String get subtitle {
    final target = (targetRole ?? '').toLowerCase();
    if (target.contains('driver')) {
      return 'Calling driver';
    }
    if (target.contains('passenger')) {
      return 'Calling passenger';
    }
    return 'Incoming call';
  }

  factory IncomingCallData.fromMap(Map<String, dynamic> map) {
    final rideId = _findString(map, ['ride_id', 'rideId']) ??
        _findNestedString(map, ['ride', 'id']);
    final callId = _findString(map, ['call_id', 'id']) ?? rideId ?? '';
    final callerName = _findString(map, ['caller_name', 'caller']) ??
        _findNestedString(map, ['driver', 'name']) ??
        _findNestedString(map, ['passenger', 'name']) ??
        'Caller';
    final callerRole = _findString(map, ['caller_role', 'from_role', 'role']) ?? '';
    final targetRole = _findString(map, ['target_role', 'recipient_role']);
    return IncomingCallData(
      callId: callId,
      rideId: rideId ?? '',
      callerName: callerName,
      callerRole: callerRole,
      targetRole: targetRole,
    );
  }

  static String? _findString(Map<String, dynamic> map, List<String> keys) {
    for (final key in keys) {
      final value = map[key];
      if (value is String && value.isNotEmpty) {
        return value;
      }
      if (value is num) {
        return value.toString();
      }
    }
    return null;
  }

  static String? _findNestedString(
    Map<String, dynamic> map,
    List<String> path,
  ) {
    var current = map;
    for (var i = 0; i < path.length; i++) {
      final key = path[i];
      final value = current[key];
      if (i == path.length - 1) {
        if (value is String && value.isNotEmpty) {
          return value;
        }
        if (value is num) {
          return value.toString();
        }
        return null;
      }
      if (value is Map<String, dynamic>) {
        current = value;
        continue;
      }
      return null;
    }
    return null;
  }
}

class IncomingCallNotifier extends ChangeNotifier {
  IncomingCallData? _incomingCall;
  String? _activeChannel;
  CallTerminationEvent? _terminationEvent;
  int _terminationVersion = 0;

  IncomingCallData? get incomingCall => _incomingCall;
  CallTerminationEvent? get terminationEvent => _terminationEvent;

  void updateForRole(String role, String? userId, String? authToken) {
    unawaited(SocketService.I.setAuthToken(authToken));
    final sanitizedChannel = _channelFor(role, userId);
    if (sanitizedChannel == null) {
      _clearCall();
      _activeChannel = null;
      return;
    }
    if (_activeChannel == sanitizedChannel) return;
    _activeChannel = sanitizedChannel;
    _clearCall();
    unawaited(
      SocketService.I.subscribePrivate(_activeChannel!, _handleEvent),
    );
  }

  void dismiss() {
    _clearCall();
  }

  // Handle FCM data payloads that mirror incoming call socket events.
 void handlePush(Map<String, dynamic> data) {
  final type = data['type']?.toString();

  if (type == 'incoming_call') {
    final call = IncomingCallData.fromMap(data);
    if (call.rideId.isEmpty || call.callId.isEmpty) {
      debugPrint('IncomingCall push ignored: missing ride_id or call_id');
      return;
    }
    _incomingCall = call;
    notifyListeners();
    return;
  }

  if (_incomingCall == null) return;

  final callId = _extractCallId(data) ?? _incomingCall!.callId;
  final rideId = _extractRideId(data) ?? _incomingCall!.rideId;

  final t = type; // <-- capture
  if (t == null) return;

  if (t == 'call_canceled' || t == 'call_ended' || t == 'call_declined') {
    _emitTermination(t, callId, rideId); // <-- now String
    _clearCall();
  }
}

  void _handleEvent(String event, Map<String, dynamic> data) {
    // Normalize Laravel-style event names (e.g. "App\\Events\\IncomingCall")
    var normalized = event.trim();
    if (normalized.startsWith('App\\Events\\')) {
      normalized = normalized.substring('App\\Events\\'.length);
    }

    debugPrint('Incoming call handler: $normalized -> $data');

    if (normalized == 'IncomingCall') {
      final call = IncomingCallData.fromMap(data);
      if (call.rideId.isEmpty || call.callId.isEmpty) {
        debugPrint('IncomingCall ignored: missing ride_id or call_id');
        return;
      }
      _incomingCall = call;
      notifyListeners();
      return;
    }

    if (_incomingCall == null) return;

    final callId = _extractCallId(data);
    final rideId = _extractRideId(data) ?? _incomingCall?.rideId ?? '';
    if (callId == null && _incomingCall == null) return;

    if (normalized == 'CallEnded' ||
        normalized == 'CallCanceled' ||
        normalized == 'CallDeclined') {
      _emitTermination(normalized, callId ?? _incomingCall!.callId, rideId);
      _clearCall();
      return;
    }
  }

  void _clearCall() {
    if (_incomingCall != null) {
      _incomingCall = null;
      notifyListeners();
    }
  }

  void _emitTermination(String type, String callId, String rideId) {
    _terminationVersion += 1;
    _terminationEvent = CallTerminationEvent(
      type: type,
      callId: callId,
      rideId: rideId,
      version: _terminationVersion,
    );
    notifyListeners();
  }

  String? _channelFor(String role, String? userId) {
    if (userId == null || userId.isEmpty) return null;
    final trimmedRole = role.trim().toLowerCase();
    if (trimmedRole.isEmpty) return null;
    return '$trimmedRole.$userId';
  }

  String? _extractCallId(Map data) {
    if (data.containsKey('call_id')) {
      return data['call_id']?.toString();
    }
    if (data.containsKey('id')) {
      return data['id']?.toString();
    }
    return null;
  }

  String? _extractRideId(Map data) {
    if (data.containsKey('ride_id')) {
      return data['ride_id']?.toString();
    }
    if (data.containsKey('rideId')) {
      return data['rideId']?.toString();
    }
    return null;
  }
}

class CallTerminationEvent {
  const CallTerminationEvent({
    required this.type,
    required this.callId,
    required this.rideId,
    required this.version,
  });

  final String type;
  final String callId;
  final String rideId;
  final int version;
}
