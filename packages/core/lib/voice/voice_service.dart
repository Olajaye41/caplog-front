import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:agora_rtc_engine/agora_rtc_engine.dart' as agora;
import 'package:permission_handler/permission_handler.dart' as ph;

import '../config.dart';

enum CallEvent {
  ringing,
  connected,
  reconnected,
  answer,
  callEnded,
  declined,
  missedCall,
  mute,
  unmute,
  speakerOn,
  speakerOff,
}

class VoiceService {
  VoiceService._();

  static final VoiceService instance = VoiceService._();

  final _events = StreamController<CallEvent>.broadcast();
  agora.RtcEngine? _engine;
  bool _initialized = false;
  String? _currentChannel;

  Stream<CallEvent> get events => _events.stream;

  Future<void> init() async {
    if (_initialized || CoreConfig.agoraAppId.isEmpty) {
      if (CoreConfig.agoraAppId.isEmpty) {
        debugPrint('VoiceService: Agora app ID is not configured');
      }
      return;
    }
    _engine = agora.createAgoraRtcEngine();
    await _engine!.initialize(agora.RtcEngineContext(
      appId: CoreConfig.agoraAppId,
      channelProfile: agora.ChannelProfileType.channelProfileCommunication,
    ));
    _engine!.enableAudio();
    _engine!.registerEventHandler(agora.RtcEngineEventHandler(
      onJoinChannelSuccess: (_, __) => _events.add(CallEvent.ringing),
      onUserJoined: (_, __, ___) => _events.add(CallEvent.connected),
      onUserOffline: (_, __, ___) => _events.add(CallEvent.callEnded),
      onLeaveChannel: (_, __) => _events.add(CallEvent.callEnded),
      onConnectionLost: (agora.RtcConnection connection) => _events.add(CallEvent.callEnded),
    ));
    _initialized = true;
  }

  Future<bool> _ensureMicPermission() async {
    final status = await ph.Permission.microphone.status;
    if (status.isGranted) return true;
    final requested = await ph.Permission.microphone.request();
    if (!requested.isGranted) {
      debugPrint('VoiceService: microphone permission denied');
    }
    return requested.isGranted;
  }

  Future<void> _ensureInitialized() async {
    if (!_initialized) {
      await init();
    }
  }

  Future<bool> joinChannel({
    required String channel,
    required int uid,
    required String token,
  }) async {
    if (!await _ensureMicPermission()) {
      _events.add(CallEvent.declined);
      return false;
    }
    await _ensureInitialized();
    final engine = _engine;
    if (engine == null) {
      return false;
    }
    _currentChannel = channel;
    _events.add(CallEvent.ringing);
    await engine.joinChannel(
      token: token,
      channelId: channel,
      uid: uid,
      options: agora.ChannelMediaOptions(
        clientRoleType: agora.ClientRoleType.clientRoleBroadcaster,
        channelProfile: agora.ChannelProfileType.channelProfileCommunication,
      ),
    );
    return true;
  }

  Future<bool> hangUp() async {
    final engine = _engine;
    if (engine == null) {
      return false;
    }
    await engine.leaveChannel();
    _currentChannel = null;
    _events.add(CallEvent.callEnded);
    return true;
  }

  Future<void> toggleMute(bool muted) async {
    _events.add(muted ? CallEvent.mute : CallEvent.unmute);
    await _engine?.muteLocalAudioStream(muted);
  }

  Future<void> toggleSpeaker(bool speakerOn) async {
    _events.add(speakerOn ? CallEvent.speakerOn : CallEvent.speakerOff);
    await _engine?.setEnableSpeakerphone(speakerOn);
  }

  bool get hasActiveCall => _currentChannel != null;

  @visibleForTesting
  void emitEventForTesting(CallEvent event) {
    _events.add(event);
  }
}
