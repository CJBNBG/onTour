import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../models/journey.dart';

/// Persistiert mehrteilige Aufzeichnungen ([Journey]) als einzelne
/// JSON-Dateien (`journeys/<id>.json`) im app-eigenen Dokumentenverzeichnis -
/// dieselbe "Datei statt Datenbank"-Philosophie und derselbe zustandslose
/// Aufbau wie TrackStorageService. Die Etappen selbst bleiben normale Tracks
/// (tracks/id.json); die Journey kennt sie nur über ihre Zusammenfassung
/// ([JourneyLeg]).
class JourneyStorageService {
  static const _folderName = 'journeys';

  Future<Directory> _directory() async {
    final documents = await getApplicationDocumentsDirectory();
    final dir = Directory('${documents.path}/$_folderName');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<void> save(Journey journey) async {
    final dir = await _directory();
    final file = File('${dir.path}/${journey.id}.json');
    await file.writeAsString(jsonEncode(journey.toJson()));
  }

  /// Lädt eine einzelne Journey - null, wenn es sie nicht (mehr) gibt oder
  /// die Datei unlesbar ist.
  Future<Journey?> load(String id) async {
    try {
      final dir = await _directory();
      final file = File('${dir.path}/$id.json');
      if (!await file.exists()) return null;
      return Journey.fromJson(jsonDecode(await file.readAsString()) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  /// Lädt alle Journeys, neueste zuerst. Beschädigte Dateien werden
  /// übersprungen.
  Future<List<Journey>> loadAll() async {
    final dir = await _directory();
    final entries = await dir.list().toList();
    final files = entries.whereType<File>().where((f) => f.path.endsWith('.json'));

    final journeys = <Journey>[];
    for (final file in files) {
      try {
        journeys.add(Journey.fromJson(jsonDecode(await file.readAsString()) as Map<String, dynamic>));
      } catch (_) {
        // Einzelne beschädigte Datei überspringen.
      }
    }
    journeys.sort((a, b) => b.startTime.compareTo(a.startTime));
    return journeys;
  }

  /// Die Journey, zu der ein Track als Etappe gehört - null, wenn er zu
  /// keiner gehört.
  Future<Journey?> findJourneyOfTrack(String trackId) async {
    for (final journey in await loadAll()) {
      if (journey.legs.any((l) => l.trackId == trackId)) return journey;
    }
    return null;
  }

  /// Löst eine (z. B. gelöschte) Etappe aus allen Journeys, in denen sie
  /// vorkommt - der Track selbst wird hier nicht angefasst.
  Future<void> removeLegEverywhere(String trackId) async {
    for (final journey in await loadAll()) {
      if (journey.legs.any((l) => l.trackId == trackId)) {
        await save(journey.withoutLeg(trackId));
      }
    }
  }

  /// Hält den Etappennamen in allen Journeys aktuell, wenn der Track
  /// umbenannt wurde.
  Future<void> renameLegEverywhere(String trackId, String newName) async {
    for (final journey in await loadAll()) {
      if (journey.legs.any((l) => l.trackId == trackId)) {
        await save(journey.withLegRenamed(trackId, newName));
      }
    }
  }

  // ignore: unintended_html_in_doc_comment
  /// Ordner der Fotos einer Journey (journeys/<id>/photos) - mit [create]
  /// wird er bei Bedarf angelegt.
  Future<Directory> photoDirectory(String journeyId, {bool create = false}) async {
    final dir = await _directory();
    final photos = Directory('${dir.path}/$journeyId/photos');
    if (create && !await photos.exists()) {
      await photos.create(recursive: true);
    }
    return photos;
  }

  Future<File> photoFile(String journeyId, String name) async {
    final dir = await photoDirectory(journeyId);
    return File('${dir.path}/$name');
  }

  /// Löscht die genannten Foto-Kopien (nicht vorhandene werden übergangen).
  Future<void> deletePhotos(String journeyId, Iterable<String> names) async {
    if (names.isEmpty) return;
    final dir = await photoDirectory(journeyId);
    for (final name in names) {
      final file = File('${dir.path}/$name');
      if (await file.exists()) {
        await file.delete();
      }
    }
  }

  Future<void> delete(String id) async {
    final dir = await _directory();
    final file = File('${dir.path}/$id.json');
    if (await file.exists()) {
      await file.delete();
    }
    // Fotos der Logbuch-Einträge mit entfernen.
    final folder = Directory('${dir.path}/$id');
    if (await folder.exists()) {
      await folder.delete(recursive: true);
    }
  }
}
