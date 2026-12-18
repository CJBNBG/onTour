/// Zentrale Tooltip-Texte der App - eine Stelle, damit gleiche Aktionen
/// überall gleich heißen.
///
/// REGELN:
/// - Aktionen: Verb mit Objekt ("Karte wählen", "Track löschen").
/// - Umschalter nennen die NÄCHSTE Aktion ("Vollbild beenden" im Vollbild).
/// - Zustandsanzeigen sind Substantive mit Wert ("Satelliten im Fix: 7").
/// - Kurz: höchstens eine Zeile.
class AppTooltips {
  AppTooltips._();

  // ==== Kartenknöpfe ====
  static const String mapStyle = 'Karte wählen';
  static const String legend = 'Legende anzeigen';
  static const String northLock = 'Nordausrichtung einrasten';
  static const String northUnlock = 'Nordausrichtung freigeben';
  static const String placeSearch = 'Ort suchen';
  static const String fullscreenEnter = 'Karte im Vollbild zeigen';
  static const String fullscreenExit = 'Vollbild beenden';
  static const String centerOnPosition = 'Auf eigene Position zentrieren';
  static const String savedTracks = 'Gespeicherte Tracks und Touren anzeigen';
  static const String attributionShow = 'Kartenquellen anzeigen';
  static const String attributionHide = 'Kartenquellen ausblenden';
  static const String destinationShow = 'Ziel auf der Karte zeigen';
  static const String destinationRemove = 'Ziel entfernen';

  // ==== Tracks ====
  static const String trackStart = 'einzelne Aufzeichnung starten';
  static const String trackRename = 'Track umbenennen';
  static const String trackExport = 'Track als GPX exportieren';
  static const String trackDelete = 'Track löschen';
  static const String importGpx = 'GPX importieren (Track oder Tour)';

  // ==== Touren ====
  static const String journeyRename = 'Tour umbenennen';
  static const String journeyExport = 'Tour als GPX exportieren';
  static const String journeyDelete = 'Tour löschen';
  static const String journeyStart = 'Tour starten (mehrteilig oder mehrtägig)';
  static const String journeyEnd = 'Tour beenden';
  static const String journeyMenu = 'Tour umbenennen oder beenden';
  static const String entryAdd = 'Notiz oder Foto zur Tour hinzufügen';
  static const String photoRemove = 'Foto entfernen';
  static const String legMenu = 'Etappe bearbeiten oder entfernen';

  // ==== Übrige ====
  static const String compassCalibrate = 'Kompass kalibrieren';
  static const String infoPage = 'Info zur App anzeigen';
  static const String unitAndScale = 'Einheit und Skala ändern';
  static const String removeTile = 'Anzeige entfernen';

  // ==== Antippbare Kacheln der Start-Seite ====
  static const String openSpeed = 'Tacho öffnen';
  static const String openCompass = 'Kompass öffnen';
  static const String openMap = 'Karte öffnen';
  static const String journeyShow = 'Tour anzeigen';
  static const String calibrateAltitude = 'Höhe kalibrieren';
  static const String stepDiagnostics = 'Schritt-Diagnose anzeigen';
  static const String stepPermission = 'Zugriff auf Bewegung erlauben';
}
