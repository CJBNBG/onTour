import 'package:geolocator/geolocator.dart';
import 'package:xml/xml.dart';

import '../models/journey.dart';
import '../models/journey_entry.dart';
import '../models/recorded_track.dart';
import '../models/track_point.dart';

/// Ergebnis des Imports einer GPX-Datei mit mehreren Tracks bzw. einer von
/// onTour exportierten mehrteiligen Aufzeichnung (siehe
/// [GpxConverter.decodeJourney]).
class GpxJourneyImport {
  /// ID der exportierten Journey (nur in onTour-Exporten vorhanden) - damit
  /// ersetzt ein erneuter Import dieselbe Journey, statt sie zu verdoppeln.
  final String? id;

  final String name;

  /// Profilname (z. B. "sailor") aus einem onTour-Export - null bei
  /// fremden Dateien.
  final String? profileName;

  /// Etappen in zeitlicher Reihenfolge.
  final List<RecordedTrack> tracks;

  /// Von Hand gewählte Etappenfarben (ARGB) aus einem onTour-Export, je
  /// Track-ID - Etappen ohne Eintrag bekommen automatisch eine Farbe.
  final Map<String, int> legColors;

  /// Logbuch-Einträge (GPX-Wegpunkte) - nur Text und Position, Fotos gehen
  /// beim Export als eigene Dateien mit und werden nicht importiert.
  final List<JourneyEntry> entries;

  const GpxJourneyImport({
    required this.id,
    required this.name,
    required this.profileName,
    required this.tracks,
    required this.legColors,
    required this.entries,
  });
}

/// Wandelt zwischen dem internen Track-Datenmodell und dem GPX-Format
/// (GPS Exchange Format, XML-basiert) um - für den Import/Export
/// aufgezeichneter Tracks (siehe README Abschnitt 20). GPX ist ein
/// offener, weit verbreiteter Standard, den u. a. Google Earth, Strava,
/// Komoot und OsmAnd lesen/schreiben können - dadurch lassen sich Tracks
/// aus dieser App an anderer Stelle weiterverwenden und umgekehrt dort
/// exportierte Tracks hier importieren.
///
/// Bewusst als reine, zustandslose Umwandlungslogik ohne jegliche
/// Datei-Ein-/Ausgabe gehalten (dafür ist `TrackImportExportService`
/// zuständig) - das hält diese Klasse einfach testbar und unabhängig
/// davon, woher der XML-Text kommt bzw. wohin er geschrieben wird.
///
/// NEU (mehrteilige Aufzeichnung): Eine Journey wird als EINE Datei mit je
/// einem `<trk>` pro Etappe exportiert (Reihenfolge = Etappenreihenfolge);
/// Name, ID und Profil stehen in `<metadata>`. Andere Programme zeigen die
/// Etappen als einzelne Tracks.
class GpxConverter {
  /// Eigener Namensraum für die onTour-Erweiterung (GPX-`<extensions>`):
  /// die Schrittzahl einer Aufzeichnung und die Angaben zur Journey. Andere
  /// Programme ignorieren unbekannte Erweiterungen.
  static const String _ontourNamespace = 'https://github.com/CJBNBG/onTour';

  // ==== Export ====

  /// Erzeugt aus einem [RecordedTrack] einen vollständigen, eigenständigen
  /// GPX-1.1-Dokumenttext (inkl. XML-Kopfzeile).
  static String encode(RecordedTrack track) {
    final builder = XmlBuilder();
    builder.processing('xml', 'version="1.0" encoding="UTF-8"');
    builder.element(
      'gpx',
      nest: () {
        _writeGpxAttributes(builder);

        builder.element(
          'metadata',
          nest: () {
            builder.element('name', nest: track.name);
            builder.element('time', nest: track.startTime.toUtc().toIso8601String());
          },
        );

        _writeTrk(builder, track, profile: track.profile);
      },
    );

    return builder.buildDocument().toXmlString(pretty: true, indent: '  ');
  }

  /// Erzeugt aus einer [Journey] und den Tracks ihrer Etappen ([tracks], in
  /// Etappenreihenfolge) eine GPX-Datei mit einem `<trk>` je Etappe.
  static String encodeJourney(Journey journey, List<RecordedTrack> tracks) {
    final builder = XmlBuilder();
    builder.processing('xml', 'version="1.0" encoding="UTF-8"');
    builder.element(
      'gpx',
      nest: () {
        _writeGpxAttributes(builder);

        builder.element(
          'metadata',
          nest: () {
            builder.element('name', nest: journey.name);
            builder.element('time', nest: journey.startTime.toUtc().toIso8601String());
            // Laut GPX-Schema stehen <extensions> am Ende von <metadata>.
            builder.element(
              'extensions',
              nest: () {
                builder.element(
                  'journey',
                  nest: () {
                    builder.attribute('xmlns', _ontourNamespace);
                    builder.attribute('id', journey.id);
                    builder.attribute('profile', journey.profile.name);
                  },
                );
              },
            );
          },
        );

        // Laut GPX-Schema stehen die Wegpunkte vor den Tracks.
        for (final entry in journey.entries) {
          _writeWpt(builder, entry);
        }

        for (final track in tracks) {
          JourneyLeg? leg;
          for (final l in journey.legs) {
            if (l.trackId == track.id) leg = l;
          }
          _writeTrk(builder, track, profile: leg?.profileName ?? track.profile, color: leg?.colorValue);
        }
      },
    );

    return builder.buildDocument().toXmlString(pretty: true, indent: '  ');
  }

  /// Schreibt einen Logbuch-Eintrag als Wegpunkt (Zeit, Name = erste Zeile,
  /// Beschreibung = ganzer Text, je Foto ein Link auf den Dateinamen).
  /// Einträge ohne Position lassen sich in GPX nicht ausdrücken und fehlen.
  static void _writeWpt(XmlBuilder builder, JourneyEntry entry) {
    final lat = entry.latitude;
    final lon = entry.longitude;
    if (lat == null || lon == null) return;
    final text = entry.text.trim();
    final firstLine = text.split('\n').first.trim();
    final name = firstLine.isEmpty ? 'Foto' : (firstLine.length > 60 ? '${firstLine.substring(0, 60)}…' : firstLine);
    builder.element(
      'wpt',
      nest: () {
        builder.attribute('lat', lat.toString());
        builder.attribute('lon', lon.toString());
        builder.element('time', nest: entry.timestamp.toUtc().toIso8601String());
        builder.element('name', nest: name);
        if (text.isNotEmpty) builder.element('desc', nest: text);
        for (final photo in entry.photoFiles) {
          builder.element(
            'link',
            nest: () {
              builder.attribute('href', photo);
              builder.element('type', nest: 'image/jpeg');
            },
          );
        }
      },
    );
  }

  static void _writeGpxAttributes(XmlBuilder builder) {
    builder.attribute('version', '1.1');
    builder.attribute('creator', 'onTour');
    builder.attribute('xmlns', 'http://www.topografix.com/GPX/1/1');
  }

  static void _writeTrk(XmlBuilder builder, RecordedTrack track, {String? profile, int? color}) {
    builder.element(
      'trk',
      nest: () {
        builder.element('name', nest: track.name);
        // Laut GPX-Schema stehen <extensions> vor <trkseg>. onTour-Angaben:
        // Profil/Farbe der Etappe und die Schrittzahl.
        if (track.steps != null || profile != null || color != null) {
          builder.element(
            'extensions',
            nest: () {
              if (profile != null || color != null) {
                builder.element(
                  'leg',
                  nest: () {
                    builder.attribute('xmlns', _ontourNamespace);
                    if (profile != null) builder.attribute('profile', profile);
                    if (color != null) builder.attribute('color', color.toString());
                  },
                );
              }
              if (track.steps != null) {
                builder.element(
                  'steps',
                  nest: () {
                    builder.attribute('xmlns', _ontourNamespace);
                    builder.text(track.steps.toString());
                  },
                );
              }
            },
          );
        }
        builder.element(
          'trkseg',
          nest: () {
            for (final point in track.points) {
              builder.element(
                'trkpt',
                nest: () {
                  builder.attribute('lat', point.latitude.toString());
                  builder.attribute('lon', point.longitude.toString());
                  if (point.altitudeMeters != null) {
                    builder.element('ele', nest: point.altitudeMeters!.toStringAsFixed(1));
                  }
                  builder.element('time', nest: point.timestamp.toUtc().toIso8601String());
                },
              );
            }
          },
        );
      },
    );
  }

  // ==== Import ====

  /// Liest einen GPX-Dokumenttext ein und liefert daraus einen
  /// vollständigen [RecordedTrack] (inkl. neu berechneter Distanz und
  /// Dauer). Die ID wird - konsistent mit `TrackRecordingService.stop()`
  /// - aus dem Startzeitpunkt des Tracks abgeleitet: Ein wiederholter
  /// Import derselben Datei überschreibt so denselben, bereits
  /// importierten Track, statt Duplikate anzulegen.
  ///
  /// [fallbackName] wird verwendet, wenn die GPX-Datei selbst keinen
  /// Namen enthält (weder `<trk><name>` noch `<metadata><name>`).
  ///
  /// Mehrere `<trk>` bzw. `<trkseg>` werden hier als EINE durchgehende
  /// Strecke behandelt - Dateien mit mehreren Tracks erkennt vorher
  /// [decodeJourney].
  ///
  /// Wirft eine [FormatException], wenn der Text kein gültiges XML ist
  /// oder keinen einzigen `<trkpt>` enthält (z. B. eine GPX-Datei, die
  /// nur einzelne Wegpunkte statt einer Strecke enthält - das deckt
  /// diese App bewusst nicht ab, siehe README).
  static RecordedTrack decode(String gpxContent, {required String fallbackName}) {
    final gpxElement = _gpxRoot(gpxContent);

    // <trkpt> koennen laut GPX-Spezifikation in mehrere <trkseg>
    // (Segmente) unterteilt sein, z. B. wenn ein GPS-Geraet zwischenzeitlich
    // das Signal verlor. Diese App unterscheidet Segmente bewusst nicht
    // gesondert und behandelt alle <trkpt> als EINE durchgehende Strecke -
    // findAllElements durchsucht dafuer rekursiv das gesamte Dokument.
    final trkptElements = gpxElement.findAllElements('trkpt').toList();
    if (trkptElements.isEmpty) {
      throw const FormatException('Die GPX-Datei enthält keine Track-Punkte (<trkpt>).');
    }

    final points = _parsePoints(trkptElements);
    if (points.isEmpty) {
      throw const FormatException('Die GPX-Datei enthält keine auswertbaren Track-Punkte.');
    }

    final trk = gpxElement.getElement('trk');
    final name = trk?.getElement('name')?.innerText ?? gpxElement.getElement('metadata')?.getElement('name')?.innerText ?? fallbackName;

    return _assemble(
      points,
      name: name,
      steps: _parseSteps(trk),
      profile: _parseLeg(trk).profile,
      fallbackName: fallbackName,
    );
  }

  /// Erkennt eine GPX-Datei mit mehreren Tracks bzw. einen onTour-Export
  /// einer mehrteiligen Aufzeichnung und liefert deren Etappen. Gibt null
  /// zurück, wenn die Datei ein gewöhnlicher Einzel-Track ist - dann gilt
  /// [decode].
  ///
  /// Jedes `<trk>` wird zu einer Etappe (eigene ID aus ihrem Startzeitpunkt);
  /// Tracks ohne auswertbare Punkte werden übersprungen.
  ///
  /// Wirft eine [FormatException], wenn der Text kein gültiges GPX ist oder
  /// keiner der Tracks auswertbare Punkte enthält.
  static GpxJourneyImport? decodeJourney(String gpxContent, {required String fallbackName}) {
    final gpxElement = _gpxRoot(gpxContent);
    final metadata = gpxElement.getElement('metadata');
    final journeyElement = metadata?.getElement('extensions')?.getElement('journey');
    final trkElements = gpxElement.findElements('trk').toList();

    if (journeyElement == null && trkElements.length < 2) return null;

    final tracks = <RecordedTrack>[];
    final legColors = <String, int>{};
    for (var i = 0; i < trkElements.length; i++) {
      final trk = trkElements[i];
      final points = _parsePoints(trk.findAllElements('trkpt').toList());
      if (points.isEmpty) continue;
      final legInfo = _parseLeg(trk);
      final track = _assemble(
        points,
        name: trk.getElement('name')?.innerText ?? 'Etappe ${i + 1}',
        steps: _parseSteps(trk),
        profile: legInfo.profile,
        fallbackName: 'Etappe ${i + 1}',
      );
      tracks.add(track);
      final color = legInfo.color;
      if (color != null) legColors[track.id] = color;
    }
    if (tracks.isEmpty) {
      throw const FormatException('Die GPX-Datei enthält keine auswertbaren Track-Punkte.');
    }
    tracks.sort((a, b) => a.startTime.compareTo(b.startTime));

    // Wegpunkte als Logbuch-Einträge (Text aus <desc>, sonst <name>). Die ID
    // ist - wie beim Anlegen in der App - der Zeitstempel in Mikrosekunden,
    // so lässt sich ein erneuter Import den vorhandenen Einträgen zuordnen.
    final entries = <JourneyEntry>[];
    for (final wpt in gpxElement.findElements('wpt')) {
      final lat = double.tryParse(wpt.getAttribute('lat') ?? '');
      final lon = double.tryParse(wpt.getAttribute('lon') ?? '');
      if (lat == null || lon == null) continue;
      final time = DateTime.tryParse(wpt.getElement('time')?.innerText ?? '')?.toLocal() ?? tracks.first.startTime;
      final desc = wpt.getElement('desc')?.innerText.trim() ?? '';
      final wptName = wpt.getElement('name')?.innerText.trim() ?? '';
      entries.add(JourneyEntry(
        id: time.microsecondsSinceEpoch.toString(),
        timestamp: time,
        latitude: lat,
        longitude: lon,
        text: desc.isNotEmpty ? desc : (wptName == 'Foto' ? '' : wptName),
      ));
    }
    entries.sort((a, b) => a.timestamp.compareTo(b.timestamp));

    final metadataName = metadata?.getElement('name')?.innerText.trim();
    return GpxJourneyImport(
      id: journeyElement?.getAttribute('id'),
      name: (metadataName == null || metadataName.isEmpty) ? fallbackName : metadataName,
      profileName: journeyElement?.getAttribute('profile'),
      tracks: tracks,
      legColors: legColors,
      entries: entries,
    );
  }

  // ==== Hilfen ====

  static XmlElement _gpxRoot(String gpxContent) {
    final document = XmlDocument.parse(gpxContent);
    final gpxElement = document.getElement('gpx');
    if (gpxElement == null) {
      throw const FormatException('Kein gültiges GPX-Dokument (Wurzelelement <gpx> fehlt).');
    }
    return gpxElement;
  }

  /// Wandelt `<trkpt>`-Elemente in [TrackPoint]s um; ungültige Punkte
  /// werden übersprungen.
  static List<TrackPoint> _parsePoints(List<XmlElement> trkptElements) {
    final points = <TrackPoint>[];
    DateTime? previousTimestamp;
    for (final trkpt in trkptElements) {
      final latText = trkpt.getAttribute('lat');
      final lonText = trkpt.getAttribute('lon');
      if (latText == null || lonText == null) continue; // ungueltiger Punkt, ueberspringen
      final lat = double.tryParse(latText);
      final lon = double.tryParse(lonText);
      if (lat == null || lon == null) continue;

      final eleText = trkpt.getElement('ele')?.innerText;
      final altitude = eleText != null ? double.tryParse(eleText) : null;

      final timeText = trkpt.getElement('time')?.innerText;
      final parsedTime = timeText != null ? DateTime.tryParse(timeText) : null;
      // Fehlt der Zeitstempel (in GPX optional), wird - statt abzubrechen -
      // einfach eine Sekunde nach dem vorherigen Punkt angenommen, damit
      // die zeitliche Reihenfolge und damit abgeleitete Werte wie die
      // Dauer weiterhin plausibel bleiben.
      final timestamp = parsedTime?.toLocal() ?? (previousTimestamp ?? DateTime.now()).add(const Duration(seconds: 1));
      previousTimestamp = timestamp;

      points.add(TrackPoint(
        latitude: lat,
        longitude: lon,
        altitudeMeters: altitude,
        // GPX kennt kein Standardfeld für die Geschwindigkeit (siehe
        // README Abschnitt 20/29) - TrackProfileCalculator schätzt sie
        // bei Bedarf ersatzweise aus Distanz/Zeit zum vorherigen Punkt.
        speedMetersPerSecond: null,
        timestamp: timestamp,
      ));
    }
    return points;
  }

  /// Profil und Farbe der Etappe aus der onTour-Erweiterung (fehlt bei
  /// fremden Dateien - dann beides null).
  static ({String? profile, int? color}) _parseLeg(XmlElement? trk) {
    final leg = trk?.getElement('extensions')?.getElement('leg');
    final colorText = leg?.getAttribute('color');
    return (
      profile: leg?.getAttribute('profile'),
      color: colorText == null ? null : int.tryParse(colorText),
    );
  }

  /// Schrittzahl aus der onTour-Erweiterung (fehlt bei fremden GPX-Dateien
  /// und bei älteren Exporten - dann null).
  static int? _parseSteps(XmlElement? trk) {
    final stepsText = trk?.getElement('extensions')?.getElement('steps')?.innerText.trim();
    final parsedSteps = stepsText == null ? null : int.tryParse(stepsText);
    return (parsedSteps != null && parsedSteps >= 0) ? parsedSteps : null;
  }

  /// Baut aus den Punkten den vollständigen [RecordedTrack] (Distanz, Dauer,
  /// ID aus dem Startzeitpunkt).
  static RecordedTrack _assemble(
    List<TrackPoint> points, {
    required String name,
    required int? steps,
    required String? profile,
    required String fallbackName,
  }) {
    var distanceMeters = 0.0;
    for (var i = 1; i < points.length; i++) {
      distanceMeters += Geolocator.distanceBetween(
        points[i - 1].latitude,
        points[i - 1].longitude,
        points[i].latitude,
        points[i].longitude,
      );
    }

    final startTime = points.first.timestamp;
    final endTime = points.last.timestamp;

    return RecordedTrack(
      id: startTime.millisecondsSinceEpoch.toString(),
      name: name.trim().isEmpty ? fallbackName : name.trim(),
      startTime: startTime,
      endTime: endTime,
      points: points,
      distanceMeters: distanceMeters,
      recordedDuration: endTime.difference(startTime),
      steps: steps,
      profile: profile,
    );
  }
}
