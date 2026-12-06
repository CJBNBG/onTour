import 'package:material_ui/material_ui.dart';

import '../models/journey.dart';
import '../models/journey_leg_color_mode.dart';
import '../models/user_profile.dart';

/// Farbpalette der Etappen: reihum vergeben ([JourneyLegColorMode.perLeg])
/// und zur freien Wahl im Dialog "Etappe bearbeiten".
const List<Color> journeyLegPalette = [
  Color(0xFFE53935),
  Color(0xFF1E88E5),
  Color(0xFF43A047),
  Color(0xFFFB8C00),
  Color(0xFF8E24AA),
  Color(0xFF00ACC1),
  Color(0xFF6D4C41),
  Color(0xFFD81B60),
];

/// Linienfarbe einer Etappe: eine von Hand gewählte Farbe hat Vorrang, sonst
/// richtet sich die Farbe nach [mode] (Profilfarbe aus den Einstellungen
/// bzw. Palette nach Position [index] in der Tour).
Color journeyLegColor({
  required Journey journey,
  required int index,
  required JourneyLeg leg,
  required JourneyLegColorMode mode,
  required Color Function(UserProfile profile) profileColor,
}) {
  final custom = leg.colorValue;
  if (custom != null) return Color(custom);
  if (mode == JourneyLegColorMode.perProfile) return profileColor(journey.profileOf(leg));
  return journeyLegPalette[index % journeyLegPalette.length];
}

/// Namen der Palettenfarben (gleiche Reihenfolge wie [journeyLegPalette]) -
/// als Tooltip an den Farbfeldern.
const List<String> journeyLegPaletteNames = [
  'Rot',
  'Blau',
  'Grün',
  'Orange',
  'Violett',
  'Türkis',
  'Braun',
  'Pink',
];
