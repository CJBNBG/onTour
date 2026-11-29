import 'package:material_ui/material_ui.dart';

import '../services/app_preferences.dart';
import '../services/battery_service.dart';

/// Zeigt einen Hinweis, wenn die Akku-Einstellung der App nicht auf
/// "Nicht eingeschränkt" steht. Gibt es nichts zu zeigen (bereits
/// uneingeschränkt, nicht ermittelbar oder dauerhaft ausgeblendet),
/// kehrt die Funktion sofort zurück.
Future<void> showBatteryHintIfNeeded(
  BuildContext context,
  AppPreferences preferences,
) async {
  if (preferences.batteryHintDismissed) return;
  final unrestricted = await BatteryService.isUnrestricted();
  if (unrestricted != false) return; // true oder null: kein Hinweis
  if (!context.mounted) return;

  await showDialog<void>(
    context: context,
    builder: (dialogContext) => _BatteryHintDialog(preferences: preferences),
  );
}

class _BatteryHintDialog extends StatefulWidget {
  final AppPreferences preferences;

  const _BatteryHintDialog({required this.preferences});

  @override
  State<_BatteryHintDialog> createState() => _BatteryHintDialogState();
}

class _BatteryHintDialogState extends State<_BatteryHintDialog> {
  bool _dontShowAgain = false;

  Future<void> _close({required bool openSettings}) async {
    if (_dontShowAgain) {
      await widget.preferences.setBatteryHintDismissed(true);
    }
    if (openSettings) await BatteryService.openSettings();
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    // Bewusst normale Text-Widgets (AlertDialog, siehe README Abschnitt 13).
    return AlertDialog(
      scrollable: true,
      icon: Icon(Icons.battery_alert, size: 36, color: theme.colorScheme.primary),
      title: const Text('Akku-Einstellung prüfen', textAlign: TextAlign.center),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Der Akku ist für onTour nicht auf "Nicht eingeschränkt" '
            'gestellt. Android kann die Aufzeichnung dann im Hintergrund '
            'stoppen oder drosseln, z. B. bei ausgeschaltetem Display. '
            'Punkte deiner Strecke können dadurch fehlen.',
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.secondaryContainer.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              'So geht es: Einstellungen öffnen, dort den Akku der App auf '
              '"Nicht eingeschränkt" bzw. "Keine Einschränkungen" stellen. '
              'Viele Hersteller haben zusätzlich eigene Stromspar-Funktionen, '
              'die Apps im Hintergrund beenden (oft "Schlafende Apps", '
              '"Autostart" oder "App-Optimierung" genannt). Schau dort nach, '
              'ob onTour ausgenommen ist.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSecondaryContainer,
              ),
            ),
          ),
          const SizedBox(height: 8),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _dontShowAgain,
            onChanged: (v) => setState(() => _dontShowAgain = v ?? false),
            title: const Text('Nicht mehr anzeigen'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => _close(openSettings: false),
          child: const Text('Später'),
        ),
        FilledButton(
          onPressed: () => _close(openSettings: true),
          child: const Text('Einstellungen öffnen'),
        ),
      ],
    );
  }
}
