import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_update/in_app_update.dart';

import '../observability/error_reporter.dart';

/// Thin seam over Google Play's In-App Updates API so the flow below can be
/// unit-tested without a device or the Play Store.
abstract class PlayUpdateApi {
  Future<AppUpdateInfo> checkForUpdate();
  Future<AppUpdateResult> startFlexibleUpdate();
  Future<void> completeFlexibleUpdate();
  Stream<InstallStatus> get installStatus;
}

/// The real API, backed by the `in_app_update` plugin (Android only).
class PluginPlayUpdateApi implements PlayUpdateApi {
  const PluginPlayUpdateApi();

  @override
  Future<AppUpdateInfo> checkForUpdate() => InAppUpdate.checkForUpdate();

  @override
  Future<AppUpdateResult> startFlexibleUpdate() =>
      InAppUpdate.startFlexibleUpdate();

  @override
  Future<void> completeFlexibleUpdate() => InAppUpdate.completeFlexibleUpdate();

  @override
  Stream<InstallStatus> get installStatus => InAppUpdate.installUpdateListener;
}

/// True only where Play In-App Updates can work: an Android release build.
/// The web build is always the latest already, and debug/profile builds are
/// never installed from Play, so the check would only fail there.
bool playUpdatesSupported() =>
    !kIsWeb && kReleaseMode && defaultTargetPlatform == TargetPlatform.android;

/// Drives Google Play's *flexible* in-app update:
///
/// 1. On launch, ask Play whether a newer version of VTMS is live.
/// 2. If so, show Play's own "Update available" dialog. The user can say no
///    and carry on; if they accept, Play downloads in the background while
///    they keep working.
/// 3. When the download finishes, [onReadyToInstall] fires so the UI can offer
///    "Restart"; [installNow] then applies the update (the app restarts).
///
/// Every failure is swallowed and logged as a warning: an update prompt must
/// never stop someone using the app. Failures are expected and harmless when
/// the app was not installed from Play (sideloaded APK, emulator).
class InAppUpdateController {
  InAppUpdateController({
    required this.onReadyToInstall,
    PlayUpdateApi? api,
    bool Function()? isSupported,
  }) : _api = api ?? const PluginPlayUpdateApi(),
       _isSupported = isSupported ?? playUpdatesSupported;

  final PlayUpdateApi _api;
  final bool Function() _isSupported;

  /// Called (at most once per app session) when a downloaded update is waiting
  /// to be installed.
  final VoidCallback onReadyToInstall;

  bool _checked = false;
  bool _readyNotified = false;
  StreamSubscription<InstallStatus>? _statusSub;

  /// Runs the launch check once per app session; later calls do nothing.
  Future<void> checkOnLaunch() async {
    if (_checked || !_isSupported()) return;
    _checked = true;
    try {
      final info = await _api.checkForUpdate();

      // A download the user accepted earlier finished while the app was
      // closed or in the background: just offer the restart.
      if (info.installStatus == InstallStatus.downloaded) {
        _notifyReady();
        return;
      }

      final available =
          info.updateAvailability == UpdateAvailability.updateAvailable;
      if (!available || !info.flexibleUpdateAllowed) return;

      _statusSub ??= _api.installStatus.listen(
        (status) {
          if (status == InstallStatus.downloaded) _notifyReady();
        },
        onError: (Object e, StackTrace s) =>
            report(e, s, feature: 'in-app-update', level: LogLevel.warn),
      );

      final result = await _api.startFlexibleUpdate();
      if (result != AppUpdateResult.success) {
        // Declined or failed: nothing will download, so stop listening. Play
        // offers the update again on a later launch.
        await _statusSub?.cancel();
        _statusSub = null;
      }
    } catch (e, s) {
      report(e, s, feature: 'in-app-update', level: LogLevel.warn);
    }
  }

  /// When the app returns to the foreground, re-offer the restart if a
  /// download finished while it was in the background and the user has not
  /// been told yet.
  Future<void> checkOnResume() async {
    if (!_checked || _readyNotified || !_isSupported()) return;
    try {
      final info = await _api.checkForUpdate();
      if (info.installStatus == InstallStatus.downloaded) _notifyReady();
    } catch (e, s) {
      report(e, s, feature: 'in-app-update', level: LogLevel.warn);
    }
  }

  /// Installs the downloaded update. Play restarts the app into the new
  /// version.
  Future<void> installNow() async {
    try {
      await _api.completeFlexibleUpdate();
    } catch (e, s) {
      report(e, s, feature: 'in-app-update', level: LogLevel.warn);
    }
  }

  void _notifyReady() {
    if (_readyNotified) return;
    _readyNotified = true;
    onReadyToInstall();
  }

  Future<void> dispose() async {
    await _statusSub?.cancel();
    _statusSub = null;
  }
}
