import 'package:material_ui/material_ui.dart';

import '../../models/user_profile.dart';

/// Dialog beim Import einer mehrteiligen Aufzeichnung (GPX mit mehreren
/// Tracks): Der Nutzer bestätigt bzw. ändert Name und Profil. Das Profil
/// bestimmt Symbol und Einheiten (z. B. sm/kn beim Segeln) der importierten
/// Journey; [initialProfile] ist nur die Vorauswahl (aus einem onTour-Export
/// bzw. das aktuell gewählte Profil).
///
/// Liefert null bei Abbruch - dann wird nichts importiert.
///
/// Bewusst normale Text-Widgets statt AutoHyphenatingText (AlertDialog, siehe
/// README Abschnitt 13); das Textfeld gehört einem eigenen State.
Future<({String name, UserProfile profile})?> showImportJourneyDialog(
  BuildContext context, {
  required String name,
  required int legCount,
  required UserProfile initialProfile,
}) {
  return showDialog<({String name, UserProfile profile})>(
    context: context,
    builder: (_) => _ImportJourneyDialog(name: name, legCount: legCount, initialProfile: initialProfile),
  );
}

class _ImportJourneyDialog extends StatefulWidget {
  final String name;
  final int legCount;
  final UserProfile initialProfile;

  const _ImportJourneyDialog({
    required this.name,
    required this.legCount,
    required this.initialProfile,
  });

  @override
  State<_ImportJourneyDialog> createState() => _ImportJourneyDialogState();
}

class _ImportJourneyDialogState extends State<_ImportJourneyDialog> {
  late final TextEditingController _controller = TextEditingController(text: widget.name);
  late UserProfile _profile = widget.initialProfile;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    Navigator.of(context).pop((name: name.isEmpty ? widget.name : name, profile: _profile));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      scrollable: true,
      title: const Text('Tour importieren'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.legCount == 1
                ? 'Die Datei enthält eine Etappe.'
                : 'Die Datei enthält ${widget.legCount} Etappen.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Name'),
          ),
          const SizedBox(height: 16),
          Text('Profil', style: theme.textTheme.labelLarge),
          const SizedBox(height: 4),
          Text(
            'Bestimmt Symbol und Einheiten, z. B. Seemeilen und Knoten beim Segeln.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in UserProfile.values)
                ChoiceChip(
                  avatar: Icon(p.icon, size: 18),
                  label: Text(p.shortLabel),
                  selected: p == _profile,
                  onSelected: (_) => setState(() => _profile = p),
                ),
            ],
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
          child: const Text('Importieren'),
        ),
      ],
    );
  }
}
