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

  Future<void> delete(String id) async {
    final dir = await _directory();
    final file = File('${dir.path}/$id.json');
    if (await file.exists()) {
      await file.delete();
    }
  }
}
