/// Wie die Etappen einer mehrteiligen Aufzeichnung auf der Karte eingefärbt
/// werden - in den Einstellungen (Unterreiter "Anzeige") wählbar. Eine von
/// Hand für eine Etappe gewählte Farbe gilt in beiden Fällen.
enum JourneyLegColorMode {
  perLeg(
    label: 'Je Etappe',
    description: 'Jede Etappe bekommt der Reihe nach eine eigene Farbe, so lassen '
        'sich die Etappen auf der Karte gut unterscheiden.',
  ),
  perProfile(
    label: 'Je Profil',
    description: 'Etappen werden in der Farbe ihres Profils gezeichnet (z. B. '
        'Segeln blau, Wandern grün) - so sieht man auf einen Blick, womit '
        'welcher Abschnitt zurückgelegt wurde.',
  );

  final String label;
  final String description;

  const JourneyLegColorMode({required this.label, required this.description});
}
