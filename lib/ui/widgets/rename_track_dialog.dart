import 'package:material_ui/material_ui.dart';

/// Dialog zum Umbenennen eines gespeicherten Tracks (Track-Liste und
/// Detailansicht, siehe README Abschnitt 78). Liefert den neuen, getrimmten
/// Namen - null bei Abbruch, leerem Namen oder unverändertem Namen.
///
/// Bewusst normale Text-Widgets statt AutoHyphenatingText: AlertDialog
/// berechnet intrinsische Breiten (siehe README Abschnitt 13). Das
/// Textfeld gehört einem eigenen State, damit der Controller erst mit dem
/// Dialog freigegeben wird (nicht schon beim Schließen der Animation).
Future<String?> showRenameTrackDialog(
  BuildContext context,
  String currentName, {
  String title = 'Track umbenennen',
  String label = 'Name des Tracks',
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _RenameTrackDialog(currentName: currentName, title: title, label: label),
  );
}

class _RenameTrackDialog extends StatefulWidget {
  final String currentName;
  final String title;
  final String label;

  const _RenameTrackDialog({required this.currentName, required this.title, required this.label});

  @override
  State<_RenameTrackDialog> createState() => _RenameTrackDialogState();
}

class _RenameTrackDialogState extends State<_RenameTrackDialog> {
  late final TextEditingController _controller = TextEditingController(text: widget.currentName)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.currentName.length);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    Navigator.of(context).pop(name.isEmpty || name == widget.currentName ? null : name);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      // scrollable: bleibt auch mit Tastatur bedienbar (siehe TrackPage,
      // Dialog "Aufzeichnung beenden").
      scrollable: true,
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textInputAction: TextInputAction.done,
        textCapitalization: TextCapitalization.sentences,
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(labelText: widget.label),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Umbenennen'),
        ),
      ],
    );
  }
}
