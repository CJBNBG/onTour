import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:gal/gal.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import 'journey_storage_service.dart';

/// Nimmt Fotos für Logbuch-Einträge einer Tour auf bzw. übernimmt sie aus der
/// Galerie und legt eine verkleinerte Kopie im app-eigenen Speicher ab
/// (`journeys/<id>/photos/`).
///
/// Mit der Kamera aufgenommene Fotos werden zusätzlich in ORIGINALAUFLÖSUNG
/// im Galerie-Album "onTour" gespeichert (Paket `gal`, über MediaStore - ab
/// Android 10 ohne Berechtigung), damit sie auch außerhalb der App verfügbar
/// sind. Aus der Galerie gewählte Fotos liegen dort ohnehin schon; für sie
/// wird nur die verkleinerte Kopie für die Tour angelegt. Die Original-Fotos
/// des Nutzers bleiben unangetastet; gelöscht wird nur die Kopie in der Tour.
///
/// Aufnahme und Auswahl laufen über die Kamera-App bzw. die Android-
/// Fotoauswahl (Paket `image_picker`) - onTour sieht nur die Fotos, die der
/// Nutzer dort bestätigt.
class JourneyPhotoService {
  /// Längste Kantenlänge der Kopie in der Tour (Pixel) und JPEG-Qualität -
  /// ein guter Kompromiss zwischen Bildqualität und Speicherbedarf.
  static const int _maxSide = 1600;
  static const int _quality = 85;

  /// Name des Galerie-Albums für aufgenommene Fotos.
  static const String galleryAlbum = 'onTour';

  final ImagePicker _picker = ImagePicker();
  final JourneyStorageService _storage = JourneyStorageService();

  /// Nimmt ein Foto mit der Kamera-App auf. Liefert den Dateinamen der Kopie
  /// in der Tour und ob das Original in der Galerie gespeichert werden
  /// konnte - null, wenn der Nutzer abgebrochen hat.
  Future<({String name, bool inGallery})?> takePhoto(String journeyId) async {
    // Ohne maxWidth/maxHeight: das Foto kommt in Originalauflösung.
    final shot = await _picker.pickImage(source: ImageSource.camera);
    if (shot == null) return null;
    final inGallery = await _saveToGallery(shot.path);
    final name = await _store(journeyId, shot.path, 0, reduce: true);
    return (name: name, inGallery: inGallery);
  }

  /// Übernimmt ein oder mehrere Fotos aus der Galerie. Liefert die
  /// Dateinamen der Kopien in der Tour (leer bei Abbruch).
  Future<List<String>> pickFromGallery(String journeyId) async {
    final files = await _picker.pickMultiImage(
      maxWidth: _maxSide.toDouble(),
      maxHeight: _maxSide.toDouble(),
      imageQuality: _quality,
    );
    final names = <String>[];
    for (var i = 0; i < files.length; i++) {
      names.add(await _store(journeyId, files[i].path, i));
    }
    return names;
  }

  /// Speichert das Original im Galerie-Album. Ein Fehlschlag (z. B.
  /// verweigerter Zugriff auf älteren Android-Versionen) ist kein Grund, die
  /// Aufnahme zu verwerfen - die Tour behält ihre Kopie.
  Future<bool> _saveToGallery(String path) async {
    try {
      await Gal.putImage(path, album: galleryAlbum);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<String> _store(String journeyId, String sourcePath, int index, {bool reduce = false}) async {
    final dir = await _storage.photoDirectory(journeyId, create: true);
    final name = '${DateTime.now().microsecondsSinceEpoch}_$index.jpg';
    final target = '${dir.path}/$name';
    var reduced = false;
    if (reduce) {
      try {
        reduced = await _reduce(sourcePath, target);
      } catch (_) {
        reduced = false;
      }
    }
    // Lässt sich das Foto nicht verkleinern, wird es unverändert kopiert.
    if (!reduced) await File(sourcePath).copy(target);
    return name;
  }

  /// Verkleinert das Foto auf höchstens [_maxSide] Pixel an der langen Seite
  /// (EXIF-Drehung wird eingerechnet) und schreibt es als JPEG nach
  /// [targetPath]. Läuft in einem eigenen Isolate, damit die Oberfläche
  /// nicht hängt. Liefert false, wenn das Bild nicht lesbar ist.
  static Future<bool> _reduce(String sourcePath, String targetPath) {
    return Isolate.run<bool>(() {
      final decoded = img.decodeImage(File(sourcePath).readAsBytesSync());
      if (decoded == null) return false;
      final oriented = img.bakeOrientation(decoded);
      final landscape = oriented.width >= oriented.height;
      final longSide = landscape ? oriented.width : oriented.height;
      final resized = longSide <= _maxSide
          ? oriented
          : (landscape ? img.copyResize(oriented, width: _maxSide) : img.copyResize(oriented, height: _maxSide));
      File(targetPath).writeAsBytesSync(img.encodeJpg(resized, quality: _quality));
      return true;
    });
  }
}
