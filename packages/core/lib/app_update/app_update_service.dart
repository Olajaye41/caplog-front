import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../api_client.dart';
import '../config.dart';
import '../utils/safe_map.dart';

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.updateAvailable,
    required this.requiredUpdate,
    required this.currentBuild,
    required this.latestBuild,
    required this.minRequiredBuild,
    this.latestVersion,
    this.storeUrl,
    this.message,
  });

  final bool updateAvailable;
  final bool requiredUpdate;
  final int currentBuild;
  final int latestBuild;
  final int minRequiredBuild;
  final String? latestVersion;
  final String? storeUrl;
  final String? message;

  bool get canOpenStore => storeUrl != null && storeUrl!.isNotEmpty;

  factory AppUpdateInfo.fromJson(Map<String, dynamic> json) {
    return AppUpdateInfo(
      updateAvailable: _readBool(json['update_available']),
      requiredUpdate: _readBool(json['required']),
      currentBuild: _readInt(json['current_build']),
      latestBuild: _readInt(json['latest_build']),
      minRequiredBuild: _readInt(json['min_required_build']),
      latestVersion: _readString(json['latest_version']),
      storeUrl: _readString(json['store_url']),
      message: _readString(json['message']),
    );
  }
}

class AppUpdateService {
  AppUpdateService({ApiClient? api})
      : _api = api ?? ApiClient(baseUrl: CoreConfig.apiBase);

  final ApiClient _api;

  Future<AppUpdateInfo?> check({required String appKey}) async {
    final platform = _currentStorePlatform();
    if (platform == null) return null;

    final packageInfo = await PackageInfo.fromPlatform();
    final currentBuild = int.tryParse(packageInfo.buildNumber) ?? 0;
    final uri = Uri(
      path: '/app-update',
      queryParameters: {
        'app': appKey,
        'platform': platform,
        'build': currentBuild.toString(),
        'version': packageInfo.version,
        'package': packageInfo.packageName,
      },
    );

    final response =
        await _api.get(uri.toString()).timeout(const Duration(seconds: 6));
    final info = AppUpdateInfo.fromJson(safeMap(response));
    return info.updateAvailable || info.requiredUpdate ? info : null;
  }

  static String? _currentStorePlatform() {
    if (kIsWeb) return null;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'android';
      case TargetPlatform.iOS:
        return 'ios';
      case TargetPlatform.fuchsia:
      case TargetPlatform.linux:
      case TargetPlatform.macOS:
      case TargetPlatform.windows:
        return null;
    }
  }
}

bool _readBool(dynamic value) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) {
    final normalized = value.toLowerCase().trim();
    return normalized == 'true' || normalized == '1' || normalized == 'yes';
  }
  return false;
}

int _readInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? 0;
  return 0;
}

String? _readString(dynamic value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}
