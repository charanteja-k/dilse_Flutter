import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:in_app_update/in_app_update.dart';

class GooglePlayUpdateService {
  /// Checks Google Play for pending flexible or immediate updates
  static Future<void> checkForPlayStoreUpdate({
    required Function(String message) onStatusMessage,
  }) async {
    // In-App Updates are only valid on Android production builds
    if (kIsWeb || !Platform.isAndroid) return;

    try {
      final AppUpdateInfo updateInfo = await InAppUpdate.checkForUpdate();

      if (updateInfo.updateAvailability == UpdateAvailability.updateAvailable) {
        // High priority updates (>= 4) trigger immediate full-screen update
        if (updateInfo.immediateUpdateAllowed &&
            (updateInfo.updatePriority >= 4)) {
          onStatusMessage('Important security update required by Google Play.');
          await InAppUpdate.performImmediateUpdate();
        }
        // Standard priority updates trigger non-blocking flexible background update
        else if (updateInfo.flexibleUpdateAllowed) {
          onStatusMessage('Downloading update in background...');
          await InAppUpdate.startFlexibleUpdate();
          // Prompt user to complete the installation
          await InAppUpdate.completeFlexibleUpdate();
          onStatusMessage('Update ready! Restarting to apply changes.');
        }
      }
    } catch (e) {
      debugPrint('[GooglePlayUpdateService] Update check skipped: $e');
    }
  }
}
