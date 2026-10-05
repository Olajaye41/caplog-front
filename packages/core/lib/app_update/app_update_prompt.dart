import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme.dart';
import 'app_update_service.dart';
import 'shorebird_update_service.dart';

class AppUpdatePrompt {
  const AppUpdatePrompt._();

  static const Duration _checkTimeout = Duration(seconds: 8);

  /// Triggers a non-blocking background check for Shorebird Over-the-air (OTA) code updates.
  static void triggerOtaCheck(
    BuildContext context, {
    bool notifyWhenReady = true,
    ShorebirdUpdateService? service,
  }) {
    final messenger =
        notifyWhenReady ? ScaffoldMessenger.maybeOf(context) : null;
    (service ?? ShorebirdUpdateService()).triggerStartupCheck(
      onNotify: messenger != null
          ? (message) {
              messenger.showSnackBar(
                SnackBar(
                  content: Row(
                    children: [
                      const Icon(Icons.system_update_alt,
                          color: Colors.white, size: 20),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          message,
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                  duration: const Duration(seconds: 6),
                  behavior: SnackBarBehavior.floating,
                ),
              );
            }
          : null,
    );
  }

  static Future<bool> maybeShow(
    BuildContext context, {
    required String appKey,
    AppUpdateService? service,
  }) async {
    AppUpdateInfo? info;
    try {
      info = await (service ?? AppUpdateService())
          .check(appKey: appKey)
          .timeout(_checkTimeout);
    } catch (error) {
      debugPrint('App update check failed: $error');
      return true;
    }

    if (info == null || !context.mounted) return true;
    return _showUpdateDialog(context, info);
  }

  static Future<bool> _showUpdateDialog(
    BuildContext context,
    AppUpdateInfo info,
  ) async {
    final canContinue = !info.requiredUpdate;
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: canContinue,
      builder: (dialogContext) {
        final title =
            info.requiredUpdate ? 'Update required' : 'Update available';
        final message = info.message ??
            (info.requiredUpdate
                ? 'This app version is no longer supported. Please update to continue.'
                : 'A newer version is available with the latest fixes and improvements.');
        final latestText = info.latestVersion == null
            ? null
            : 'Latest version: ${info.latestVersion}';

        return AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(message),
              if (latestText != null) ...[
                const SizedBox(height: 12),
                Text(
                  latestText,
                  style: Theme.of(dialogContext).textTheme.bodySmall,
                ),
              ],
            ],
          ),
          actions: [
            if (canContinue)
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Later'),
              ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.primary,
                foregroundColor: Colors.white,
              ),
              onPressed: info.canOpenStore
                  ? () async {
                      await _openStore(info.storeUrl!);
                      if (dialogContext.mounted) {
                        Navigator.of(dialogContext).pop(canContinue);
                      }
                    }
                  : () => Navigator.of(dialogContext).pop(canContinue),
              icon: const Icon(Icons.system_update_alt, size: 18),
              label: const Text('Update'),
            ),
          ],
        );
      },
    );

    return result ?? canContinue;
  }

  static Future<void> _openStore(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
