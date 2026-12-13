/// Ein Logbuch-Eintrag einer mehrteiligen Aufzeichnung ([Journey]): ein
/// Wegpunkt mit Zeitstempel, Position, Text und optional Fotos.
///
/// VORBEREITET, NOCH OHNE OBERFLÄCHE: Das Modell existiert schon, damit sich
/// das Dateiformat der Journey später (Notizen und Fotos, geplant als
/// eigener Schritt) nicht mehr ändern muss. [Journey.entries] bleibt bis
/// dahin leer.
class JourneyEntry {
  final String id;
  final DateTime timestamp;

  /// Position zum Zeitpunkt des Eintrags - null, wenn keine bekannt war.
  final double? latitude;
  final double? longitude;

  final String text;

  /// Dateinamen der Fotos (relativ zum Foto-Ordner der Journey, geplant:
  /// `journeys/<id>/photos/`).
  final List<String> photoFiles;

  const JourneyEntry({
    required this.id,
    required this.timestamp,
    this.latitude,
    this.longitude,
    this.text = '',
    this.photoFiles = const [],
  });

  /// Kopie mit geändertem Text und/oder geänderter Fotoliste (Zeitpunkt und
  /// Position eines Eintrags ändern sich nicht).
  JourneyEntry copyWith({String? text, List<String>? photoFiles}) => JourneyEntry(
        id: id,
        timestamp: timestamp,
        latitude: latitude,
        longitude: longitude,
        text: text ?? this.text,
        photoFiles: photoFiles ?? this.photoFiles,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'ts': timestamp.toIso8601String(),
        if (latitude != null) 'lat': latitude,
        if (longitude != null) 'lng': longitude,
        'text': text,
        'photos': photoFiles,
      };

  factory JourneyEntry.fromJson(Map<String, dynamic> json) => JourneyEntry(
        id: json['id'] as String,
        timestamp: DateTime.parse(json['ts'] as String),
        latitude: (json['lat'] as num?)?.toDouble(),
        longitude: (json['lng'] as num?)?.toDouble(),
        text: (json['text'] as String?) ?? '',
        photoFiles: [
          for (final p in (json['photos'] as List?) ?? const []) p as String,
        ],
      );
}
