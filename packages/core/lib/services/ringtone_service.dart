import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class RingtoneService {
  static const String _audioAssetPath = 'packages/core/assets/audio/marimba_ringtone.mp3';

  static AudioPlayer _player = AudioPlayer();
  static bool _playing = false;
  static bool _initialized = false;
  static int _playSessionId = 0;

  static Future<void> _ensureInitialized() async {
    if (_initialized) return;
    _player.audioCache.prefix = '';
    await _player.setReleaseMode(ReleaseMode.loop);
    await _player.setVolume(1.0);
    try {
      await _player.setAudioContext(
        AudioContext(
          iOS: AudioContextIOS(
            category: AVAudioSessionCategory.playback,
            options: const {
              AVAudioSessionOptions.duckOthers,
            },
          ),
          android: const AudioContextAndroid(
            isSpeakerphoneOn: true,
            stayAwake: true,
            contentType: AndroidContentType.music,
            usageType: AndroidUsageType.notificationRingtone,
            audioFocus: AndroidAudioFocus.gainTransientMayDuck,
          ),
        ),
      );
    } catch (e) {
      debugPrint('RingtoneService audio context setup error: $e');
    }
    _initialized = true;
  }

  static void start() {
    if (kIsWeb) return;
    _playing = true;
    final sessionId = ++_playSessionId;
    unawaited(_play(sessionId));
  }

  static void stop() {
    if (kIsWeb) return;
    _playing = false;
    _playSessionId++;
    unawaited(_player.stop());
  }

  static Future<void> _play(int sessionId) async {
    try {
      await _ensureInitialized();
      if (!_playing || sessionId != _playSessionId) return;
      await _player.stop();
      if (!_playing || sessionId != _playSessionId) return;
      await _player.play(
        AssetSource(_audioAssetPath),
      );
    } catch (error) {
      debugPrint('RingtoneService playback failed: $error');
      try {
        if (_playing && sessionId == _playSessionId) {
          SystemSound.play(SystemSoundType.alert);
        }
      } catch (_) {
        // Ignore if the platform sound is unavailable.
      }
    }
  }

  @visibleForTesting
  static bool get isPlaying => _playing;

  @visibleForTesting
  static set playerForTesting(AudioPlayer player) {
    _player = player;
    _initialized = false;
  }

  @visibleForTesting
  static void resetForTesting() {
    _playing = false;
    _initialized = false;
    _playSessionId++;
  }
}
