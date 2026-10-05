import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../theme.dart';
import 'app_update_service.dart';
import 'shorebird_update_service.dart';

/// A subtle, professional widget displaying the app version and Shorebird OTA patch info,
/// with manual "Check for updates" capabilities.
class OtaUpdateInfoWidget extends StatefulWidget {
  const OtaUpdateInfoWidget({
    super.key,
    required this.appName,
    this.fallbackVersion = '1.0.0',
    this.appKey,
    this.showCheckButton = true,
  });

  final String appName;
  final String fallbackVersion;
  final String? appKey;
  final bool showCheckButton;

  @override
  State<OtaUpdateInfoWidget> createState() => _OtaUpdateInfoWidgetState();
}

class _OtaUpdateInfoWidgetState extends State<OtaUpdateInfoWidget> {
  final ShorebirdUpdateService _shorebird = ShorebirdUpdateService();
  String? _version;
  int? _patchNumber;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _loadVersionInfo();
  }

  Future<void> _loadVersionInfo() async {
    String versionString = widget.fallbackVersion;
    try {
      final info = await PackageInfo.fromPlatform();
      versionString = 'v${info.version}+${info.buildNumber}';
    } catch (_) {}

    final patch = await _shorebird.readCurrentPatchNumber();

    if (mounted) {
      setState(() {
        _version = versionString;
        _patchNumber = patch;
      });
    }
  }

  Future<void> _manualCheck() async {
    if (_checking) return;
    setState(() => _checking = true);

    try {
      // 1. Check Shorebird OTA patch
      final otaResult = await _shorebird.checkAndDownloadUpdate(
        context: context,
        showRestartNotification: false,
      );

      // Refresh current patch info
      final currentPatch = await _shorebird.readCurrentPatchNumber();
      if (mounted) {
        setState(() => _patchNumber = currentPatch);
      }

      // 2. Check native store update if appKey provided
      AppUpdateInfo? storeInfo;
      if (widget.appKey != null) {
        try {
          storeInfo = await AppUpdateService().check(appKey: widget.appKey!);
        } catch (_) {}
      }

      if (!mounted) return;

      if (storeInfo != null && storeInfo.updateAvailable) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              storeInfo.message ??
                  'A newer app store version (${storeInfo.latestVersion ?? "latest"}) is available.',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else if (otaResult.type == ShorebirdResultType.patchDownloaded) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'A new update was downloaded. Restart the app to apply changes.',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else if (otaResult.type == ShorebirdResultType.restartRequired) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'An update is already staged. Please restart the app.',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Your app is up to date!'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Update check failed: $e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _checking = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final versionDisplay = _version ?? widget.fallbackVersion;
    final patchDisplay =
        _patchNumber != null ? ' (Patch #$_patchNumber)' : '';

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: widget.showCheckButton && !_checking ? _manualCheck : null,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${widget.appName} $versionDisplay$patchDisplay',
                  style: const TextStyle(
                    color: AppTheme.muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (_checking) ...[
                  const SizedBox(width: 8),
                  const SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.5,
                      valueColor:
                          AlwaysStoppedAnimation<Color>(AppTheme.muted),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (widget.showCheckButton && !_checking)
          TextButton(
            onPressed: _manualCheck,
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            ),
            child: const Text(
              'Check for updates',
              style: TextStyle(
                fontSize: 11,
                color: AppTheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
    );
  }
}
