import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../models/journey_entry.dart';
import '../services/journey_photo_service.dart';
import '../services/journey_storage_service.dart';
import 'widgets/journey_photo_thumb.dart';

/// Ergebnis der Eingabeseite: Text und die Dateinamen der Fotos.
typedef JourneyEntryResult = ({String text, List<String> photos});

/// Eingabeseite für einen Logbuch-Eintrag einer Tour: Notiz und Fotos
/// (Kamera oder Galerie). Mit [entry] wird ein vorhandener Eintrag
/// bearbeitet, sonst ein neuer angelegt. Liefert per `Navigator.pop` ein
/// [JourneyEntryResult] - null bei Abbruch.
///
/// Fotos werden sofort als verkleinerte Kopie im app-eigenen Speicher
/// abgelegt (siehe JourneyPhotoService). Bei Abbruch werden die in dieser
/// Sitzung neu hinzugekommenen Kopien wieder gelöscht; entfernte
/// vorhandene Fotos werden erst beim Speichern gelöscht.
class JourneyEntryPage extends StatefulWidget {
  final String journeyId;
  final JourneyEntry? entry;

  const JourneyEntryPage({super.key, required this.journeyId, this.entry});

  @override
  State<JourneyEntryPage> createState() => _JourneyEntryPageState();
}

class _JourneyEntryPageState extends State<JourneyEntryPage> {
  final JourneyPhotoService _photoService = JourneyPhotoService();
  final JourneyStorageService _storage = JourneyStorageService();
  late final TextEditingController _controller = TextEditingController(text: widget.entry?.text ?? '');
  late final List<String> _photos = [...?widget.entry?.photoFiles];

  /// In dieser Sitzung neu aufgenommene bzw. gewählte Fotos.
  final Set<String> _added = {};

  /// Bereits gespeicherte Fotos, die der Nutzer entfernt hat.
  final Set<String> _removed = {};

  String? _photoDir;
  bool _busy = false;

  bool get _canSave => _controller.text.trim().isNotEmpty || _photos.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() {}));
    unawaited(_loadPhotoDir());
  }

  Future<void> _loadPhotoDir() async {
    final dir = await _storage.photoDirectory(widget.journeyId, create: true);
    if (!mounted) return;
    setState(() => _photoDir = dir.path);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _takePhoto() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final shot = await _photoService.takePhoto(widget.journeyId);
      if (shot != null && mounted) {
        setState(() {
          _photos.add(shot.name);
          _added.add(shot.name);
        });
        if (!shot.inGallery) {
          _showError('Das Foto wurde nicht in der Galerie gespeichert.');
        }
      }
    } catch (_) {
      _showError('Das Foto konnte nicht aufgenommen werden.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickPhotos() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final names = await _photoService.pickFromGallery(widget.journeyId);
      if (names.isNotEmpty && mounted) {
        setState(() {
          _photos.addAll(names);
          _added.addAll(names);
        });
      }
    } catch (_) {
      _showError('Die Fotos konnten nicht übernommen werden.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _removePhoto(String name) {
    setState(() => _photos.remove(name));
    if (_added.remove(name)) {
      // Erst in dieser Sitzung hinzugekommen: Kopie sofort löschen.
      unawaited(_storage.deletePhotos(widget.journeyId, [name]));
    } else {
      _removed.add(name);
    }
  }

  Future<void> _save() async {
    await _storage.deletePhotos(widget.journeyId, _removed);
    if (!mounted) return;
    Navigator.of(context).pop((text: _controller.text.trim(), photos: List<String>.of(_photos)));
  }

  Future<void> _cancel() async {
    await _storage.deletePhotos(widget.journeyId, _added);
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final dir = _photoDir;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_cancel());
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Abbrechen',
            icon: const Icon(Icons.close),
            onPressed: () => unawaited(_cancel()),
          ),
          title: Text(widget.entry == null ? 'Neue Notiz' : 'Eintrag bearbeiten'),
          actions: [
            TextButton(
              onPressed: (_canSave && !_busy) ? () => unawaited(_save()) : null,
              child: const Text('Speichern'),
            ),
          ],
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextField(
                controller: _controller,
                minLines: 4,
                maxLines: null,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Notiz',
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : _takePhoto,
                      icon: const Icon(Icons.photo_camera_outlined),
                      label: const Text('Foto aufnehmen'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : _pickPhotos,
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Aus Galerie'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (dir == null)
                const Center(child: CircularProgressIndicator())
              else
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final name in _photos)
                      JourneyPhotoThumb(
                        file: File('$dir/$name'),
                        onRemove: () => _removePhoto(name),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
