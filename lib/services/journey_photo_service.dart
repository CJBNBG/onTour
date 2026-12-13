import 'dart:io';

import 'package:image_picker/image_picker.dart';

import 'journey_storage_service.dart';

/// Nimmt Fotos für Logbuch-Einträge einer Tour auf bzw. übernimmt sie aus der
/// Galerie und legt eine verkleinerte Kopie im app-eigenen Speicher ab
/// (`journeys/<id>/photos/`). Die Original-Fotos des Nutzers bleiben
/// unangetastet; gelöscht wird nur die Kopie.
///
/// Aufnahme und Auswahl laufen über die Kamera-App bzw. die Android-
/// Fotoauswahl (Paket `image_picker`) - onTour braucht dafür weder die
/// Kamera- noch eine Speicher-Berechtigung und sieht nur die Fotos, die der
/// Nutzer dort bestätigt.
class JourneyPhotoService {
  /// Längste Kantenlänge der gespeicherten Kopie (Pixel) und JPEG-Qualität -
  /// ein guter Kompromiss zwischen Bildqualität und Speicherbedarf.
  static const double _maxSide = 1600;
  static const int _quality = 85;

  final ImagePicker _picker = ImagePicker();
  final JourneyStorageService _storage = JourneyStorageService();

  /// Nimmt ein Foto mit der Kamera-App auf. Liefert den Dateinamen der
  /// gespeicherten Kopie - null, wenn der Nutzer abgebrochen hat.
  Future<String?> takePhoto(String journeyId) async {
    final file = await _picker.pickImage(
      source: ImageSource.camera,
      maxWidth: _maxSide,
      maxHeight: _maxSide,
      imageQuality: _quality,
    );
    if (file == null) return null;
    return _store(journeyId, file.path, 0);
  }

  /// Übernimmt ein oder mehrere Fotos aus der Galerie. Liefert die
  /// Dateinamen der gespeicherten Kopien (leer bei Abbruch).
  Future<List<String>> pickFromGallery(String journeyId) async {
    final files = await _picker.pickMultiImage(
      maxWidth: _maxSide,
      maxHeight: _maxSide,
      imageQuality: _quality,
    );
    final names = <String>[];
    for (var i = 0; i < files.length; i++) {
      names.add(await _store(journeyId, files[i].path, i));
    }
    return names;
  }

  Future<String> _store(String journeyId, String sourcePath, int index) async {
    final dir = await _storage.photoDirectory(journeyId, create: true);
    final name = '${DateTime.now().microsecondsSinceEpoch}_$index.jpg';
    await File(sourcePath).copy('${dir.path}/$name');
    return name;
  }
}
