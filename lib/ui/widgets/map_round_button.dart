import 'package:material_ui/material_ui.dart';

/// Runder, halbtransparenter Knopf für Karten-Überlagerungen (Kartenwahl,
/// Legende, Nordausrichtung, Suche, Vollbild, ...). EIN gemeinsamer Baustein
/// statt je Knopf eigener Material/InkWell-Konstruktion - der [tooltip] ist
/// Pflicht, damit kein Knopf mehr ohne Beschriftung entstehen kann (Tooltip
/// bei langem Drücken bzw. Hover, zugleich Beschriftung für TalkBack).
///
/// Texte stehen zentral in util/app_tooltips.dart (Regel: Tätigkeiten als
/// Verb mit Objekt, bei Umschaltern die nächste Aktion).
///
/// [icon] für das Normalfall-Symbol; für Sonderfälle (z. B. drehender Pfeil
/// mit Schloss) stattdessen ein eigenes [child]. [highlighted] hebt den Knopf
/// hervor (z. B. eingerastete Nordausrichtung, aktives Vollbild).
class MapRoundButton extends StatelessWidget {
  final String tooltip;
  final VoidCallback onPressed;
  final IconData? icon;
  final Widget? child;
  final bool highlighted;

  const MapRoundButton({
    super.key,
    required this.tooltip,
    required this.onPressed,
    this.icon,
    this.child,
    this.highlighted = false,
  }) : assert(icon != null || child != null, 'MapRoundButton braucht ein icon oder ein child.');

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: highlighted ? scheme.primaryContainer : scheme.surface.withValues(alpha: 0.9),
        shape: const CircleBorder(),
        elevation: 4,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: child ??
                Icon(
                  icon,
                  color: highlighted ? scheme.onPrimaryContainer : scheme.primary,
                ),
          ),
        ),
      ),
    );
  }
}
