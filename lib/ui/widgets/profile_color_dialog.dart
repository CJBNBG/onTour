import 'package:material_ui/material_ui.dart';

import '../../models/user_profile.dart';
import '../../util/journey_colors.dart';

/// Dialog zur Wahl der Farbe eines Profils (Einstellungen → Anzeige →
/// Touren): Ein Tipp auf ein Farbfeld übernimmt die Farbe sofort,
/// "Standard" stellt die ursprüngliche Profilfarbe wieder her. Liefert
/// `(colorValue: argb)`, `(colorValue: null)` für "Standard" und null bei
/// Abbruch.
///
/// Normale Text-Widgets (AlertDialog, siehe README Abschnitt 13).
Future<({int? colorValue})?> showProfileColorDialog(
  BuildContext context, {
  required UserProfile profile,
  required int current,
  required bool customized,
}) {
  return showDialog<({int? colorValue})>(
    context: context,
    builder: (dialogContext) {
      final onSurface = Theme.of(dialogContext).colorScheme.onSurface;
      return AlertDialog(
        title: Text('Farbe für ${profile.shortLabel}'),
        content: Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (var i = 0; i < journeyLegPalette.length; i++)
              Tooltip(
                message: journeyLegPaletteNames[i],
                child: InkResponse(
                  onTap: () => Navigator.of(dialogContext).pop((colorValue: journeyLegPalette[i].toARGB32())),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: journeyLegPalette[i],
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: current == journeyLegPalette[i].toARGB32() ? onSurface : Colors.transparent,
                        width: 3,
                      ),
                    ),
                    child: current == journeyLegPalette[i].toARGB32() ? const Icon(Icons.check, color: Colors.white) : null,
                  ),
                ),
              ),
          ],
        ),
        actions: [
          if (customized)
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop((colorValue: null)),
              child: const Text('Standard'),
            ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Abbrechen'),
          ),
        ],
      );
    },
  );
}
