import 'dart:math';

/// Timing thresholds and helpers for rider matching in Logistics and Marketplace.
class RiderAssignmentTiming {
  /// User can resend ride request after 3 minutes (180 seconds).
  static const int resendThresholdSeconds = 180;

  /// User can cancel request after 5 minutes (300 seconds).
  static const int cancelThresholdSeconds = 300;

  /// Format seconds into mm:ss string (e.g. 02:45).
  static String formatDuration(int totalSeconds) {
    final s = max(0, totalSeconds);
    final minutes = s ~/ 60;
    final seconds = s % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  /// Calculates elapsed seconds given an optional creation/request timestamp
  /// and local elapsed seconds counter.
  static int calculateElapsedSeconds({
    DateTime? startedAt,
    DateTime? lastResentAt,
    int localElapsedSeconds = 0,
    DateTime? now,
  }) {
    final current = now ?? DateTime.now().toUtc();
    if (lastResentAt != null) {
      final diff = current.difference(lastResentAt.toUtc()).inSeconds;
      return max(0, diff);
    }
    if (startedAt != null) {
      final diff = current.difference(startedAt.toUtc()).inSeconds;
      if (diff >= 0) {
        return max(diff, localElapsedSeconds);
      }
    }
    return max(0, localElapsedSeconds);
  }

  /// Checks if resend is permitted (>= 3 minutes).
  static bool canResend(int elapsedSeconds) =>
      elapsedSeconds >= resendThresholdSeconds;

  /// Checks if cancel is permitted (>= 5 minutes).
  static bool canCancel(int elapsedSeconds) =>
      elapsedSeconds >= cancelThresholdSeconds;

  /// Remaining seconds until resend is unlocked.
  static int remainingUntilResend(int elapsedSeconds) =>
      max(0, resendThresholdSeconds - elapsedSeconds);

  /// Remaining seconds until cancel is unlocked.
  static int remainingUntilCancel(int elapsedSeconds) =>
      max(0, cancelThresholdSeconds - elapsedSeconds);
}
