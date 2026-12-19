import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:url_launcher/url_launcher.dart';

/// Checks the Play Store for an available update and starts it when asked.
///
/// Only Play-installed Android builds can report an update; everywhere else
/// (or when offline) this quietly reports no update.
class AppUpdateService {
  bool _checked = false;
  bool updateAvailable = false;

  Future<bool> checkForUpdate() async {
    if (_checked) return updateAvailable;
    _checked = true;
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      final info = await InAppUpdate.checkForUpdate();
      updateAvailable =
          info.updateAvailability == UpdateAvailability.updateAvailable;
    } catch (error) {
      debugPrint('In-app update check skipped: $error');
      updateAvailable = false;
    }
    return updateAvailable;
  }

  Future<void> startUpdate() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      final result = await InAppUpdate.performImmediateUpdate();
      switch (result) {
        case AppUpdateResult.success:
          return;
        case AppUpdateResult.userDeniedUpdate:
          return;
        case AppUpdateResult.inAppUpdateFailed:
          await _openPlayStore();
      }
    } on PlatformException catch (error) {
      debugPrint('In-app update unavailable: $error');
      await _openPlayStore();
    } catch (error) {
      debugPrint('In-app update failed: $error');
      await _openPlayStore();
    }
  }

  Future<void> _openPlayStore() async {
    final market = Uri.parse('market://details?id=in.drapelive.summit');
    final web = Uri.parse(
      'https://play.google.com/store/apps/details?id=in.drapelive.summit',
    );
    try {
      if (await launchUrl(market, mode: LaunchMode.externalApplication)) return;
      await launchUrl(web, mode: LaunchMode.externalApplication);
    } catch (error) {
      debugPrint('Could not open Play Store: $error');
    }
  }
}
