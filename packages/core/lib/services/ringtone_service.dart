import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class RingtoneService {
  static bool _playing = false;
  static Timer? _timer;

  static void start() {
    if (kIsWeb || _playing) return;
    _playing = true;
    _playOnce();
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) {
      _playOnce();
    });
  }

  static void stop() {
    if (kIsWeb || !_playing) return;
    _playing = false;
    _timer?.cancel();
    _timer = null;
  }

  static void _playOnce() {
    try {
      SystemSound.play(SystemSoundType.alert);
    } catch (_) {
      // Ignore if system sound is unavailable.
    }
  }
}
