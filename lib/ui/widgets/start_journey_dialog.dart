import 'package:material_ui/material_ui.dart';

/// Dialog zum Benennen einer neuen mehrteiligen Aufzeichnung (Journey).
/// Liefert den Namen - bei leerem Feld den Vorschlag [suggestedName] - und
/// null bei Abbruch.
///
/// Bewusst normale Text-Widgets statt AutoHyphenatingText: AlertDialog
/// berechnet intrinsische Breiten (siehe README Abschnitt 13). Das Textfeld
/// gehört einem eigenen State, damit der Controller erst mit dem Dialog
/// freigegeben wird (wie bei showRenameTrackDialog).
Future<String?> showStartJourneyDialog(BuildContext context, String suggestedName) {
  return showDialog<String>(
    context: context,
    builder: (_) => _StartJourneyDialog(suggestedName: suggestedName),
  );
}

class _StartJourneyDialog extends StatefulWidget {
  final String suggestedName;

  const _StartJourneyDialog({required this.suggestedName});

  @override
  State<_StartJourneyDialog> createState() => _StartJourneyDialogState();
}

class _StartJourneyDialogState extends State<_StartJourneyDialog> {
  late final TextEditingController _controller = TextEditingController(text: widget.suggestedName)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.suggestedName.length);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    Navigator.of(context).pop(name.isEmpty ? widget.suggestedName : name);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      // scrollable: bleibt auch mit Tastatur bedienbar.
      scrollable: true,
      title: const Text('Tour starten'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Die erste Etappe startet sofort. Jede weitere Etappe wird dieser '
            'Tour zugeordnet, bis du sie beendest.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            autofocus: true,
            textInputAction: TextInputAction.done,
            textCapitalization: TextCapitalization.sentences,
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(labelText: 'Name'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Starten'),
        ),
      ],
    );
  }
}
