import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:in_app_update/in_app_update.dart';

import 'diagnostic_log_service.dart';

/// Zustand eines flexiblen Play-Store-Updates.
enum AppUpdateState {
  /// Kein Update unterwegs.
  none,

  /// Update wird im Hintergrund geladen (Nutzer hat im Google-Dialog zugestimmt).
  downloading,

  /// Update ist geladen und wartet auf die Installation (App-Neustart).
  downloaded,
}

/// Prüft über die Play In-App Updates API (Paket `in_app_update`) auf eine
/// neuere Version und lädt sie als FLEXIBLES Update im Hintergrund.
///
/// Funktioniert nur bei Installation über den Play Store - in Debug-Builds
/// (flutter run) liefert die API einen Fehler, der hier verschluckt wird.
///
/// Lebt - wie TrackRecordingService - einmalig in HomeShell. Die Prüfung
/// läuft höchstens einmal pro Prozess ([checkForUpdate]). Der AUFRUFER
/// (HomeShell) stellt sicher, dass dabei keine Track-Aufzeichnung läuft:
/// Die Installation beendet den App-Prozess.
class AppUpdateService extends ChangeNotifier {
  /// Update erst anbieten, wenn es mindestens so viele Tage im Play Store
  /// liegt (0 = sofort). Gibt Google Zeit, es sicher auszuliefern, und
  /// vermeidet Nachfragen bei jedem Hotfix.
  static const int minStalenessDays = 0;

  AppUpdateState _state = AppUpdateState.none;
  bool _checked = false;
  bool _disposed = false;
  StreamSubscription<InstallStatus>? _installSubscription;

  AppUpdateState get state => _state;

  /// Prüft einmalig auf ein Update und startet ggf. das flexible Update.
  /// Fehler werden verschluckt (reiner Komfort-Zusatz).
  Future<void> checkForUpdate() async {
    if (_checked || !Platform.isAndroid) return;
    _checked = true;
    try {
      final info = await InAppUpdate.checkForUpdate();

      // Ein in einem früheren Prozess geladenes Update wartet noch auf die
      // Installation.
      if (info.installStatus == InstallStatus.downloaded) {
        _setState(AppUpdateState.downloaded);
        return;
      }

      if (info.updateAvailability != UpdateAvailability.updateAvailable) return;
      if (!info.flexibleUpdateAllowed) {
        unawaited(DiagnosticLogService.instance.log(
          'Update: flexibel nicht erlaubt (${info.flexibleAllowedPreconditions})',
        ));
        return;
      }
      if ((info.clientVersionStalenessDays ?? 0) < minStalenessDays) return;

      unawaited(DiagnosticLogService.instance.log(
        'Update verfügbar (Versionscode ${info.availableVersionCode})',
      ));

      // Fortschritt/Ende des Downloads kommt über den Listener - das
      // Future von startFlexibleUpdate() endet schon mit der Zustimmung
      // des Nutzers im Google-Dialog, NICHT mit dem Ende des Downloads.
      _installSubscription ??= InAppUpdate.installUpdateListener.listen(
        _onInstallStatus,
        onError: (Object _) {},
      );

      final result = await InAppUpdate.startFlexibleUpdate();
      if (result == AppUpdateResult.success) {
        // Falls der Download schon fertig gemeldet wurde, nicht zurücksetzen.
        if (_state == AppUpdateState.none) _setState(AppUpdateState.downloading);
      } else {
        _setState(AppUpdateState.none); // Nutzer hat abgelehnt / Fehler
      }
    } catch (e) {
      unawaited(DiagnosticLogService.instance.log('Update-Prüfung fehlgeschlagen: $e'));
    }
  }

  void _onInstallStatus(InstallStatus status) {
    switch (status) {
      case InstallStatus.downloading:
        _setState(AppUpdateState.downloading);
      case InstallStatus.downloaded:
        unawaited(DiagnosticLogService.instance.log('Update geladen'));
        _setState(AppUpdateState.downloaded);
      case InstallStatus.failed:
      case InstallStatus.canceled:
        _setState(AppUpdateState.none);
      default:
        break;
    }
  }

  /// Installiert das geladene Update; die App startet dabei neu. Nur
  /// aufrufen, wenn keine Aufzeichnung läuft (prüft HomeShell).
  Future<void> installDownloadedUpdate() async {
    if (_state != AppUpdateState.downloaded) return;
    try {
      await InAppUpdate.completeFlexibleUpdate();
    } catch (_) {
      // Dann bleibt es bei der bisherigen Version, nächste Chance beim
      // nächsten Start.
    }
  }

  void _setState(AppUpdateState state) {
    if (_state == state) return;
    _state = state;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _installSubscription?.cancel();
    _installSubscription = null;
    super.dispose();
  }
}
