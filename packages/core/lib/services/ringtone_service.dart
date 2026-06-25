import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class RingtoneService {
  static const String _audioAssetPath = 'audio/marimba_ringtone.mp3';

  static final AudioPlayer _player = AudioPlayer();
  static bool _playing = false;
  static bool _initialized = false;

  static Future<void> _ensureInitialized() async {
    if (_initialized) return;
    await _player.setReleaseMode(ReleaseMode.loop);
    await _player.setVolume(1.0);
    _initialized = true;
  }

  static void start() {
    if (kIsWeb || _playing) return;
    _playing = true;
    unawaited(_play());
  }

  static void stop() {
    if (kIsWeb || !_playing) return;
    _playing = false;
    unawaited(_player.stop());
  }

  static Future<void> _play() async {
    try {
      await _ensureInitialized();
      if (!_playing) return;
      await _player.stop();
      await _player.play(
        AssetSource('packages/core/$_audioAssetPath'),
      );
    } catch (error) {
      debugPrint('RingtoneService playback failed: $error');
      try {
        if (_playing) {
          SystemSound.play(SystemSoundType.alert);
        }
      } catch (_) {
        // Ignore if the platform sound is unavailable.
      }
    }
  }
}
