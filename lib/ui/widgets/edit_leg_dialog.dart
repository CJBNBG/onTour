import 'package:material_ui/material_ui.dart';

import '../../models/user_profile.dart';
import '../../util/journey_colors.dart';

/// Dialog "Etappe bearbeiten" (Detailansicht einer mehrteiligen
/// Aufzeichnung): Name, Profil und Linienfarbe. Die Farbe ist entweder
/// "Automatisch" (gemäß Einstellung, [colorValue] = null) oder ein Feld der
/// Palette ([journeyLegPalette]). Liefert null bei Abbruch.
///
/// Bewusst normale Text-Widgets statt AutoHyphenatingText (AlertDialog, siehe
/// README Abschnitt 13); das Textfeld gehört einem eigenen State.
Future<({String name, UserProfile profile, int? colorValue})?> showEditLegDialog(
  BuildContext context, {
  required String name,
  required UserProfile profile,
  required int? colorValue,
}) {
  return showDialog<({String name, UserProfile profile, int? colorValue})>(
    context: context,
    builder: (_) => _EditLegDialog(name: name, profile: profile, colorValue: colorValue),
  );
}

class _EditLegDialog extends StatefulWidget {
  final String name;
  final UserProfile profile;
  final int? colorValue;

  const _EditLegDialog({required this.name, required this.profile, required this.colorValue});

  @override
  State<_EditLegDialog> createState() => _EditLegDialogState();
}

class _EditLegDialogState extends State<_EditLegDialog> {
  late final TextEditingController _controller = TextEditingController(text: widget.name);
  late UserProfile _profile = widget.profile;
  late int? _colorValue = widget.colorValue;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    Navigator.of(context).pop((
      name: name.isEmpty ? widget.name : name,
      profile: _profile,
      colorValue: _colorValue,
    ));
  }

  Widget _swatch(Color color, String name) {
    final selected = _colorValue == color.toARGB32();
    final swatch = Semantics(
      button: true,
      selected: selected,
      child: InkResponse(
        onTap: () => setState(() => _colorValue = color.toARGB32()),
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(
              color: selected ? Theme.of(context).colorScheme.onSurface : Colors.transparent,
              width: 3,
            ),
          ),
          child: selected ? const Icon(Icons.check, size: 18, color: Colors.white) : null,
        ),
      ),
    );
    return Tooltip(message: name, child: swatch);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      scrollable: true,
      title: const Text('Etappe bearbeiten'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _controller,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Name'),
          ),
          const SizedBox(height: 16),
          Text('Profil', style: theme.textTheme.labelLarge),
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
          const SizedBox(height: 16),
          Text('Farbe', style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ChoiceChip(
                label: const Text('Automatisch'),
                selected: _colorValue == null,
                onSelected: (_) => setState(() => _colorValue = null),
              ),
              for (var i = 0; i < journeyLegPalette.length; i++) _swatch(journeyLegPalette[i], journeyLegPaletteNames[i]),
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
          child: const Text('Übernehmen'),
        ),
      ],
    );
  }
}
