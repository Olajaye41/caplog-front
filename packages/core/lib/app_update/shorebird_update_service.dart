import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

/// The result of an OTA patch check and update operation.
enum ShorebirdResultType {
  /// The app is already running the latest available patch or release code.
  upToDate,

  /// A new OTA patch was found, downloaded, and is ready for the next restart.
  patchDownloaded,

  /// A patch was previously downloaded and requires an app restart to apply.
  restartRequired,

  /// Shorebird updater is unavailable (e.g. running in debug mode, web, or non-Shorebird build).
  unavailable,

  /// An error occurred while checking for or downloading the patch.
  error,
}

class ShorebirdCheckResult {
  const ShorebirdCheckResult({
    required this.type,
    this.message,
    this.currentPatch,
    this.nextPatch,
    this.error,
  });

  final ShorebirdResultType type;
  final String? message;
  final int? currentPatch;
  final int? nextPatch;
  final Object? error;

  bool get isSuccess =>
      type == ShorebirdResultType.upToDate ||
      type == ShorebirdResultType.patchDownloaded ||
      type == ShorebirdResultType.restartRequired;

  @override
  String toString() =>
      'ShorebirdCheckResult(type: $type, message: $message, currentPatch: $currentPatch, nextPatch: $nextPatch)';
}

/// Service managing Over-the-air (OTA) code updates via Shorebird.
class ShorebirdUpdateService {
  ShorebirdUpdateService({ShorebirdUpdater? updater})
      : _updater = updater ?? ShorebirdUpdater();

  final ShorebirdUpdater _updater;

  /// Whether Shorebird code push is supported and active in the current build environment.
  /// Returns false in debug builds, unpatched builds, web, or when the Shorebird engine is absent.
  bool get isAvailable {
    if (kIsWeb) return false;
    try {
      return _updater.isAvailable;
    } catch (_) {
      return false;
    }
  }

  /// Reads the current patch number applied to this app (null if base release or unavailable).
  Future<int?> readCurrentPatchNumber() async {
    if (!isAvailable) return null;
    try {
      final patch = await _updater.readCurrentPatch();
      return patch?.number;
    } catch (e) {
      debugPrint('[ShorebirdUpdateService] Failed reading current patch: $e');
      return null;
    }
  }

  /// Reads the next patch number that has been downloaded and staged for next launch.
  Future<int?> readNextPatchNumber() async {
    if (!isAvailable) return null;
    try {
      final patch = await _updater.readNextPatch();
      return patch?.number;
    } catch (e) {
      debugPrint('[ShorebirdUpdateService] Failed reading next patch: $e');
      return null;
    }
  }

  /// Checks the Shorebird servers for an available OTA patch.
  Future<UpdateStatus> checkForUpdate({UpdateTrack? track}) async {
    if (!isAvailable) return UpdateStatus.unavailable;
    try {
      return await _updater.checkForUpdate(track: track);
    } catch (e) {
      debugPrint('[ShorebirdUpdateService] Check for update error: $e');
      return UpdateStatus.unavailable;
    }
  }

  /// Downloads and stages the latest patch.
  /// Returns true if the download succeeded, false otherwise.
  Future<bool> downloadPatch({UpdateTrack? track}) async {
    if (!isAvailable) return false;
    try {
      await _updater.update(track: track);
      return true;
    } catch (e) {
      debugPrint('[ShorebirdUpdateService] Patch download error: $e');
      return false;
    }
  }

  /// Checks for an update and automatically downloads it if one is available.
  /// Optionally notifies the user if a patch was downloaded and staged.
  Future<ShorebirdCheckResult> checkAndDownloadUpdate({
    BuildContext? context,
    bool showRestartNotification = false,
    UpdateTrack? track,
  }) async {
    if (!isAvailable) {
      return const ShorebirdCheckResult(
        type: ShorebirdResultType.unavailable,
        message: 'Shorebird OTA updater is unavailable in this build.',
      );
    }

    try {
      final currentPatch = await readCurrentPatchNumber();
      final status = await checkForUpdate(track: track);

      switch (status) {
        case UpdateStatus.upToDate:
          return ShorebirdCheckResult(
            type: ShorebirdResultType.upToDate,
            message: 'App is running the latest OTA code version.',
            currentPatch: currentPatch,
          );

        case UpdateStatus.restartRequired:
          final nextPatch = await readNextPatchNumber();
          if (showRestartNotification && context != null && context.mounted) {
            _showRestartNotification(context);
          }
          return ShorebirdCheckResult(
            type: ShorebirdResultType.restartRequired,
            message: 'Update is downloaded and will apply when the app is restarted.',
            currentPatch: currentPatch,
            nextPatch: nextPatch,
          );

        case UpdateStatus.outdated:
          debugPrint('[ShorebirdUpdateService] New patch available. Downloading...');
          final downloaded = await downloadPatch(track: track);
          if (downloaded) {
            final nextPatch = await readNextPatchNumber();
            if (showRestartNotification && context != null && context.mounted) {
              _showRestartNotification(context);
            }
            return ShorebirdCheckResult(
              type: ShorebirdResultType.patchDownloaded,
              message: 'New OTA code patch was successfully downloaded.',
              currentPatch: currentPatch,
              nextPatch: nextPatch,
            );
          } else {
            return ShorebirdCheckResult(
              type: ShorebirdResultType.error,
              message: 'Failed to download OTA patch.',
              currentPatch: currentPatch,
            );
          }

        case UpdateStatus.unavailable:
          return ShorebirdCheckResult(
            type: ShorebirdResultType.unavailable,
            message: 'Update server is currently unavailable.',
            currentPatch: currentPatch,
          );
      }
    } catch (error) {
      debugPrint('[ShorebirdUpdateService] checkAndDownloadUpdate exception: $error');
      return ShorebirdCheckResult(
        type: ShorebirdResultType.error,
        message: 'Error during OTA update check: $error',
        error: error,
      );
    }
  }

  /// Fire-and-forget startup check that runs asynchronously in the background
  /// without blocking UI rendering or app boot.
  void triggerStartupCheck({
    void Function(String message)? onNotify,
  }) {
    if (!isAvailable) return;
    // Delay slightly to let the main UI transition complete smoothly
    Future.delayed(const Duration(seconds: 2), () async {
      try {
        final result = await checkAndDownloadUpdate();
        if (result.type == ShorebirdResultType.patchDownloaded && onNotify != null) {
          onNotify(
            'An update has been installed. Restart the app to apply changes.',
          );
        }
      } catch (e) {
        debugPrint('[ShorebirdUpdateService] Startup background check error: $e');
      }
    });
  }

  void _showRestartNotification(BuildContext context) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Row(
          children: [
            Icon(Icons.system_update_alt, color: Colors.white, size: 20),
            SizedBox(width: 12),
            Expanded(
              child: Text(
                'An update has been installed. Restart the app to apply changes.',
                style: TextStyle(fontSize: 13),
              ),
            ),
          ],
        ),
        duration: const Duration(seconds: 6),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
