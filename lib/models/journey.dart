import 'journey_entry.dart';
import 'recorded_track.dart';
import 'user_profile.dart';

/// Zustand einer mehrteiligen Aufzeichnung.
enum JourneyStatus { active, completed }

/// Zusammenfassung einer Etappe (eines normal gespeicherten [RecordedTrack])
/// innerhalb einer [Journey].
///
/// Bewusst nur die Kennzahlen und nicht die Punkte: So lassen sich Liste und
/// Gesamtwerte anzeigen, ohne bei jedem Aufruf alle Track-Dateien (mit
/// Tausenden Punkten) laden zu müssen. Die Punkte selbst bleiben im Track
/// ([trackId], siehe TrackStorageService). Der Name hier ist der Name zum
/// Zeitpunkt des Speicherns.
class JourneyLeg {
  final String trackId;
  final String name;
  final DateTime startTime;
  final double distanceMeters;
  final int durationSeconds;
  final int? steps;

  /// Profil, in dem die Etappe aufgezeichnet wurde (Name eines UserProfile) -
  /// null = Profil der Journey (ältere Etappen, importierte fremde Dateien).
  final String? profileName;

  /// Von Hand gewählte Linienfarbe (ARGB-Wert) - null = automatisch (siehe
  /// util/journey_colors.dart).
  final int? colorValue;

  const JourneyLeg({
    required this.trackId,
    required this.name,
    required this.startTime,
    required this.distanceMeters,
    required this.durationSeconds,
    this.steps,
    this.profileName,
    this.colorValue,
  });

  factory JourneyLeg.fromTrack(RecordedTrack track) => JourneyLeg(
        trackId: track.id,
        name: track.name,
        startTime: track.startTime,
        distanceMeters: track.distanceMeters,
        durationSeconds: track.recordedDuration.inSeconds,
        steps: track.steps,
        profileName: track.profile,
      );

  /// Kopie mit geänderten Angaben; [clearColor] setzt die Farbe auf
  /// "automatisch" zurück.
  JourneyLeg copyWith({String? name, String? profileName, int? colorValue, bool clearColor = false}) => JourneyLeg(
        trackId: trackId,
        name: name ?? this.name,
        startTime: startTime,
        distanceMeters: distanceMeters,
        durationSeconds: durationSeconds,
        steps: steps,
        profileName: profileName ?? this.profileName,
        colorValue: clearColor ? null : (colorValue ?? this.colorValue),
      );

  JourneyLeg withName(String newName) => copyWith(name: newName);

  Map<String, dynamic> toJson() => {
        'trackId': trackId,
        'name': name,
        'startTime': startTime.toIso8601String(),
        'distanceMeters': distanceMeters,
        'durationSeconds': durationSeconds,
        if (steps != null) 'steps': steps,
        if (profileName != null) 'profile': profileName,
        if (colorValue != null) 'color': colorValue,
      };

  factory JourneyLeg.fromJson(Map<String, dynamic> json) => JourneyLeg(
        trackId: json['trackId'] as String,
        name: json['name'] as String,
        startTime: DateTime.parse(json['startTime'] as String),
        distanceMeters: (json['distanceMeters'] as num).toDouble(),
        durationSeconds: (json['durationSeconds'] as num).toInt(),
        steps: (json['steps'] as num?)?.toInt(),
        profileName: json['profile'] as String?,
        colorValue: (json['color'] as num?)?.toInt(),
      );
}

/// Eine mehrteilige Aufzeichnung (z. B. ein mehrtägiger Törn): eine
/// geordnete Kette von Etappen ([legs]), jede ein normaler, einzeln
/// gespeicherter Track.
///
/// Der Anzeigename ist frei wählbar; das Symbol in der Oberfläche kommt aus
/// [profile] (das Profil, in dem die Journey angelegt wurde - unabhängig
/// vom später gerade gewählten Profil). Etappen können in anderen Profilen
/// aufgezeichnet sein (z. B. ein Landgang beim Segeln).
class Journey {
  /// Millisekunden des Startzeitpunkts seit der Unix-Epoche - zugleich
  /// Dateiname (siehe JourneyStorageService).
  final String id;
  final String name;
  final UserProfile profile;
  final JourneyStatus status;
  final DateTime startTime;

  /// Zeitpunkt des Abschlusses - null, solange aktiv.
  final DateTime? endTime;

  /// Etappen in zeitlicher Reihenfolge.
  final List<JourneyLeg> legs;

  /// Logbuch (Notizen/Fotos) - vorbereitet, bis dahin leer.
  final List<JourneyEntry> entries;

  const Journey({
    required this.id,
    required this.name,
    required this.profile,
    required this.status,
    required this.startTime,
    this.endTime,
    this.legs = const [],
    this.entries = const [],
  });

  factory Journey.create({required String name, required UserProfile profile}) {
    final now = DateTime.now();
    return Journey(
      id: now.millisecondsSinceEpoch.toString(),
      name: name,
      profile: profile,
      status: JourneyStatus.active,
      startTime: now,
    );
  }

  /// Namensvorschlag, z. B. "Vom 30.11.2026".
  static String suggestName(DateTime date) {
    final d = date.day.toString().padLeft(2, '0');
    final m = date.month.toString().padLeft(2, '0');
    return 'Vom $d.$m.${date.year}';
  }

  // ==== Profil der Etappen ====

  /// Profil einer Etappe - das eigene, sonst das der Journey.
  UserProfile profileOf(JourneyLeg leg) => UserProfile.fromName(leg.profileName) ?? profile;

  /// true, wenn die Etappe in die Gesamtwerte (Strecke, Dauer, Tempo) und
  /// die Profil-Diagramme eingeht: nur Etappen im Profil der Journey. Eine
  /// Wanderung während eines Törns zählt also keine Seemeilen dazu.
  bool counts(JourneyLeg leg) => profileOf(leg) == profile;

  /// true, wenn mindestens eine Etappe nicht in die Gesamtwerte eingeht.
  bool get hasExcludedLegs => legs.any((l) => !counts(l));

  // ==== Gesamtwerte (aus den Etappen berechnet) ====

  double get totalDistanceMeters => legs.where(counts).fold(0.0, (sum, leg) => sum + leg.distanceMeters);

  /// Summe der aufgezeichneten Zeiten der zählenden Etappen (ohne
  /// Liegezeiten zwischen den Etappen).
  Duration get totalDuration => Duration(seconds: legs.where(counts).fold(0, (sum, leg) => sum + leg.durationSeconds));

  /// Summe der Schritte ALLER Etappen - null, wenn keine Etappe Schritte hat.
  int? get totalSteps {
    int? total;
    for (final leg in legs) {
      final s = leg.steps;
      if (s != null) total = (total ?? 0) + s;
    }
    return total;
  }

  // ==== Änderungen (die Klasse ist unveränderlich) ====

  /// Fügt eine Etappe hinzu bzw. ersetzt die mit derselben Track-ID
  /// (erneutes Speichern darf keine Dublette erzeugen).
  Journey withLeg(JourneyLeg leg) {
    final updated = [
      for (final l in legs)
        if (l.trackId != leg.trackId) l,
      leg,
    ]..sort((a, b) => a.startTime.compareTo(b.startTime));
    return copyWith(legs: updated);
  }

  Journey withoutLeg(String trackId) => copyWith(legs: [
        for (final l in legs)
          if (l.trackId != trackId) l,
      ]);

  /// Übernimmt einen geänderten Track-Namen in die Zusammenfassung.
  Journey withLegRenamed(String trackId, String newName) => copyWith(legs: [
        for (final l in legs) l.trackId == trackId ? l.withName(newName) : l,
      ]);

  /// Ändert Name, Profil und/oder Farbe einer Etappe; [clearColor] setzt die
  /// Farbe auf "automatisch" zurück.
  Journey withLegEdited(
    String trackId, {
    String? name,
    String? profileName,
    int? colorValue,
    bool clearColor = false,
  }) =>
      copyWith(legs: [
        for (final l in legs)
          l.trackId == trackId ? l.copyWith(name: name, profileName: profileName, colorValue: colorValue, clearColor: clearColor) : l,
      ]);

  /// Fügt einen Logbuch-Eintrag hinzu bzw. ersetzt den mit derselben ID.
  Journey withEntry(JourneyEntry entry) {
    final updated = [
      for (final e in entries)
        if (e.id != entry.id) e,
      entry,
    ]..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return copyWith(entries: updated);
  }

  Journey withoutEntry(String entryId) => copyWith(entries: [
        for (final e in entries)
          if (e.id != entryId) e,
      ]);

  Journey completed(DateTime at) => copyWith(status: JourneyStatus.completed, endTime: at);

  Journey copyWith({
    String? name,
    JourneyStatus? status,
    DateTime? endTime,
    List<JourneyLeg>? legs,
    List<JourneyEntry>? entries,
  }) =>
      Journey(
        id: id,
        name: name ?? this.name,
        profile: profile,
        status: status ?? this.status,
        startTime: startTime,
        endTime: endTime ?? this.endTime,
        legs: legs ?? this.legs,
        entries: entries ?? this.entries,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'profile': profile.name,
        'status': status.name,
        'startTime': startTime.toIso8601String(),
        if (endTime != null) 'endTime': endTime!.toIso8601String(),
        'legs': [for (final l in legs) l.toJson()],
        'entries': [for (final e in entries) e.toJson()],
      };

  factory Journey.fromJson(Map<String, dynamic> json) => Journey(
        id: json['id'] as String,
        name: json['name'] as String,
        profile: UserProfile.fromName(json['profile'] as String?) ?? UserProfile.sailor,
        status: JourneyStatus.values.firstWhere(
          (s) => s.name == json['status'],
          orElse: () => JourneyStatus.completed,
        ),
        startTime: DateTime.parse(json['startTime'] as String),
        endTime: json['endTime'] == null ? null : DateTime.parse(json['endTime'] as String),
        legs: [
          for (final l in (json['legs'] as List?) ?? const []) JourneyLeg.fromJson(l as Map<String, dynamic>),
        ],
        entries: [
          for (final e in (json['entries'] as List?) ?? const []) JourneyEntry.fromJson(e as Map<String, dynamic>),
        ],
      );
}
