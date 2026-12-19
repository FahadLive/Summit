import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

class AppVersionInfo {
  const AppVersionInfo({required this.version, required this.buildNumber});
  final String version;
  final String buildNumber;

  /// Unique identifier for an installed build, e.g. `2.1.0+1`.
  String get id => '$version+$buildNumber';
}

typedef AppVersionProvider = Future<AppVersionInfo?> Function();

/// Reads the installed app version. Returns null when unavailable (for example
/// in a unit test without platform channels) so callers can skip version logic.
Future<AppVersionInfo?> readPlatformAppVersion() async {
  try {
    final info = await PackageInfo.fromPlatform();
    return AppVersionInfo(
      version: info.version,
      buildNumber: info.buildNumber,
    );
  } catch (error) {
    debugPrint('App version unavailable: $error');
    return null;
  }
}
