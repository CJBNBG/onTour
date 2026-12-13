import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/journey.dart';
import '../models/recorded_track.dart';
import '../util/gpx_converter.dart';
import '../util/track_formatter.dart';
import 'journey_storage_service.dart';
import 'track_storage_service.dart';

/// Ergebnis eines GPX-Imports: entweder ein einzelner Track oder - bei einer
/// Datei mit mehreren Tracks bzw. einem onTour-Export einer mehrteiligen
/// Aufzeichnung - eine Journey mit ihren Etappen.
class GpxImportResult {
  final RecordedTrack? track;
  final GpxJourneyImport? journey;

  const GpxImportResult.track(RecordedTrack this.track) : journey = null;
  const GpxImportResult.journey(GpxJourneyImport this.journey) : track = null;
}

/// Kapselt Export (als GPX-Datei über den nativen Android-"Teilen"-Dialog)
/// und Import (über einen Datei-Auswahl-Dialog) aufgezeichneter Tracks -
/// siehe README Abschnitt 20 für den Hintergrund. Nutzt intern
/// [GpxConverter] für die eigentliche Formatumwandlung und kümmert sich
/// nur um die Datei-Ein-/Ausgabe drumherum.
class TrackImportExportService {
  /// Schreibt den Track als GPX-Datei in das app-eigene, temporäre
  /// Verzeichnis (Paket `path_provider`) und öffnet anschließend den
  /// nativen "Teilen"-Dialog (Paket `share_plus`) - darüber kann die
  /// Datei z. B. in der Dateien-App gespeichert, per Mail verschickt oder
  /// in eine andere GPS-App importiert werden. Bewusst KEIN direktes
  /// Schreiben in einen für den Nutzer sichtbaren Ordner (dafür wäre unter
  /// aktuellem Android die Storage Access Framework-Zustimmung des
  /// Nutzers nötig) - der Teilen-Dialog deckt "irgendwo dauerhaft
  /// speichern" bereits mit ab (z. B. per "In Dateien speichern").
  Future<void> exportTrack(RecordedTrack track) async {
    final gpxContent = GpxConverter.encode(track);
    final tempDir = await getTemporaryDirectory();
    final file = File('${tempDir.path}/${_fileNameFor(track)}');
    await file.writeAsString(gpxContent);

    await SharePlus.instance.share(
      ShareParams(files: [XFile(file.path)], text: track.name),
    );
  }

  /// Öffnet den nativen Datei-Auswahl-Dialog (Paket `file_picker`,
  /// beschränkt auf `.gpx`-Dateien) und liefert bei erfolgreicher Auswahl
  /// den daraus gelesenen Track zurück - null, wenn der Nutzer den Dialog
  /// abgebrochen hat. Speichert den Track selbst NICHT - das obliegt der
  /// aufrufenden Seite (siehe TrackPage), damit diese z. B. nach dem
  /// Import noch die Liste neu laden oder eine Bestätigung anzeigen kann.
  ///
  /// WICHTIG (API seit file_picker 12): `FilePicker.pickFiles()` wird
  /// direkt statisch aufgerufen (kein `FilePicker.platform`-Umweg mehr,
  /// das Paket wurde auf eine föderierte Plugin-Architektur umgestellt)
  /// und liefert eine `List<PlatformFile>` statt eines `FilePickerResult?`
  /// - eine leere Liste bedeutet "Nutzer hat abgebrochen", nicht mehr
  /// `null`. Siehe README Abschnitt 20.
  ///
  /// Wirft eine [FormatException] weiter nach oben, wenn die gewählte
  /// Datei kein auswertbares GPX enthält (siehe GpxConverter.decode) - die
  /// aufrufende Seite fängt das ab und zeigt eine verständliche
  /// Fehlermeldung an.
  Future<RecordedTrack?> pickAndImportTrack() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['gpx'],
    );
    if (files.isEmpty) return null; // Nutzer hat den Dialog abgebrochen

    final path = files.single.path;
    if (path == null) return null; // sollte auf Android praktisch nicht vorkommen

    final content = await File(path).readAsString();
    final fallbackName = TrackFormatter.suggestName(DateTime.now());
    return GpxConverter.decode(content, fallbackName: fallbackName);
  }

  /// Exportiert eine mehrteilige Aufzeichnung als EINE GPX-Datei (je Etappe
  /// ein `<trk>`) über den "Teilen"-Dialog. Etappen, deren Track nicht mehr
  /// gespeichert ist, fehlen in der Datei. Liefert false, wenn gar kein
  /// Track mehr vorhanden ist (dann wird nichts geteilt).
  Future<bool> exportJourney(Journey journey) async {
    final storage = TrackStorageService();
    final tracks = <RecordedTrack>[];
    for (final leg in journey.legs) {
      final track = await storage.load(leg.trackId);
      if (track != null) tracks.add(track);
    }
    if (tracks.isEmpty) return false;

    final gpxContent = GpxConverter.encodeJourney(journey, tracks);
    final tempDir = await getTemporaryDirectory();
    final file = File('${tempDir.path}/${_sanitizedFileName(journey.name)}');
    await file.writeAsString(gpxContent);

    // Die Fotos der Logbuch-Einträge (nur die der Wegpunkte in der GPX-Datei)
    // gehen als weitere Dateien mit - der Teilen-Dialog nimmt mehrere an.
    final photoStorage = JourneyStorageService();
    final photos = <XFile>[];
    for (final entry in journey.entries) {
      if (entry.latitude == null || entry.longitude == null) continue;
      for (final name in entry.photoFiles) {
        final photo = await photoStorage.photoFile(journey.id, name);
        if (await photo.exists()) photos.add(XFile(photo.path));
      }
    }

    await SharePlus.instance.share(
      ShareParams(files: [XFile(file.path), ...photos], text: journey.name),
    );
    return true;
  }

  /// Wie [pickAndImportTrack], erkennt aber zusätzlich Dateien mit mehreren
  /// Tracks bzw. onTour-Exporte mehrteiliger Aufzeichnungen (Ergebnis dann
  /// als Journey). Speichert selbst nichts. Null bei Abbruch; wirft eine
  /// [FormatException] bei unbrauchbaren Dateien.
  Future<GpxImportResult?> pickAndImport() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['gpx'],
    );
    if (files.isEmpty) return null;

    final path = files.single.path;
    if (path == null) return null;

    final content = await File(path).readAsString();
    final fallbackName = TrackFormatter.suggestName(DateTime.now());
    final journey = GpxConverter.decodeJourney(content, fallbackName: fallbackName);
    if (journey != null) return GpxImportResult.journey(journey);
    return GpxImportResult.track(GpxConverter.decode(content, fallbackName: fallbackName));
  }

  /// Dateiname für den Export - unerlaubte Zeichen im Tracknamen werden
  /// durch Unterstriche ersetzt, damit auf allen Zielsystemen (auch nach
  /// dem Teilen z. B. per Mail-Anhang) ein gültiger Dateiname entsteht.
  String _fileNameFor(RecordedTrack track) {
    return _sanitizedFileName(track.name);
  }

  String _sanitizedFileName(String name) {
    final sanitized = name.replaceAll(RegExp(r'[^A-Za-z0-9äöüÄÖÜß _-]'), '_');
    return '$sanitized.gpx';
  }
}
