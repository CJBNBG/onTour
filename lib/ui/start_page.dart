import 'dart:async';
import 'dart:math' as math;

import 'package:auto_hyphenating_text/auto_hyphenating_text.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:wakelock_plus/wakelock_plus.dart';

import '../models/journey.dart';
import '../models/journey_leg_color_mode.dart';
import '../models/start_grid_columns.dart';
import '../models/user_profile.dart';
import '../services/altitude_correction.dart';
import '../services/app_preferences.dart';
import '../services/device_status_service.dart';
import '../services/journey_storage_service.dart';
import '../services/live_data_service.dart';
import '../services/pressure_trend_service.dart';
import '../services/step_counter_service.dart';
import '../services/track_recording_service.dart';
import '../util/app_tooltips.dart';
import '../util/coordinate_formatter.dart';
import '../util/speed_formatter.dart';
import '../util/track_formatter.dart';
import '../models/step_count_mode.dart';
import 'journey_detail_page.dart';
import 'widgets/compass_dial.dart';
import 'widgets/recording_indicator.dart';
import 'widgets/camping_data_section.dart';

/// Start-/Übersichtsseite (siehe README Abschnitt 56/57): Links eine
/// vertikale Leiste mit den Profilen (Wandern / Segeln / Rad-Moto /
/// Reisen / Eigene), rechts die zum gewählten Profil gehörenden
/// Anzeigen ("Slots") als Kacheln. Das gewählte Profil ist in der Leiste
/// hervorgehoben und wird über [AppPreferences] gespeichert.
///
/// SPALTEN (README Abschnitt 57): Auf schmalen Displays (Smartphone) steht
/// jede Kachel in einer eigenen Zeile - Werte wie Tempo oder Kurs sind
/// dann flache Kacheln (Beschriftung links, Wert rechts), und die
/// Kompassrose bekommt den übrigen Platz. Auf breiten Displays gibt es
/// zwei Spalten mit höheren Kacheln. Einstellbar: Automatisch / 1 / 2
/// Spalten ([StartGridColumns]).
///
/// Die Seite hält ihre Sensoren über [LiveDataService] nur so lange und
/// nur in dem Umfang am Laufen, wie die belegten Slots sie brauchen -
/// beim Verlassen der Seite (Tab-Wechsel) stoppt alles, wie bei den
/// übrigen Seiten (siehe HomeShell).
///
/// Ein Antippen der Tempo- bzw. Kompass-Kachel öffnet die zugehörige
/// Vollansicht (Tacho, Kompass), siehe [onOpenTab]. Die Höhen-Kachel öffnet
/// die Höhenkalibrierung (README Abschnitt 61); Luftdruck und Position haben
/// keine eigene Seite (Abschnitt 58). Die Tempo-Kachel zeigt zusätzlich das
/// Stillstand-/Bewegungs-Symbol (früher in der Statuszeile).
class StartPage extends StatefulWidget {
  final AppPreferences preferences;
  final DeviceStatusService status;
  final PressureTrendService pressureService;

  /// NEU (README Abschnitt 72): Schrittzähler für die Schritte-Kachel.
  final StepCounterService stepService;

  /// Für den Aufzeichnungs-Indikator unten in der Profil-Leiste (siehe
  /// [RecordingIndicator], README Abschnitt 64).
  final TrackRecordingService recordingService;

  /// Wechselt in HomeShell auf den Tab mit dem übergebenen Index.
  final ValueChanged<int> onOpenTab;

  const StartPage({
    super.key,
    required this.preferences,
    required this.status,
    required this.pressureService,
    required this.stepService,
    required this.recordingService,
    required this.onOpenTab,
  });

  @override
  State<StartPage> createState() => _StartPageState();
}

class _StartPageState extends State<StartPage> {
  /// Tab-Indizes in HomeShell (Start 0, Tacho 1, Kompass 2, Track 3,
  /// Einstellungen 4) - bei Änderungen der Tab-Reihenfolge anpassen.
  static const int _tabTacho = 1;
  static const int _tabCompass = 2;
  static const int _tabTrack = 3;

  static final NumberFormat _oneDecimal = NumberFormat('0.0', 'de_DE');
  static final NumberFormat _noDecimal = NumberFormat('0', 'de_DE');

  /// Höhen der flachen Kacheln im einspaltigen Layout.
  static const double _compactTileHeight = 80;
  static const double _compactTallTileHeight = 88;
  static const double _compactMapTileHeight = 96;

  final JourneyStorageService _journeyStorage = JourneyStorageService();

  /// Die aktive Tour für die Tour-Kachel - null, wenn keine aktiv ist.
  Journey? _journey;

  /// Hält die Tour-Kachel aktuell, wenn eine Aufzeichnung startet oder endet
  /// (nur bei Änderung von Zustand/Tour, nicht bei jedem GPS-Punkt).
  StreamSubscription<void>? _recordingSubscription;
  String? _recordingKey;

  late final LiveDataService _live = LiveDataService(
    status: widget.status,
    pressureService: widget.pressureService,
    stepService: widget.stepService,
    accuracyMode: widget.preferences.speedAccuracyMode,
  );

  @override
  void initState() {
    super.initState();
    // Bildschirm bleibt an, solange die Start-Seite sichtbar ist - analog
    // zur Tacho- und Kompass-Seite.
    WakelockPlus.enable();
    widget.preferences.addListener(_syncRequirements);
    _syncRequirements();
    _recordingKey = _recordingKeyNow();
    _recordingSubscription = widget.recordingService.updates.listen((_) {
      final key = _recordingKeyNow();
      if (key == _recordingKey) return;
      _recordingKey = key;
      if (mounted) setState(() {});
    });
  }

  String _recordingKeyNow() => '${widget.recordingService.state.name}|${widget.recordingService.journeyId}';

  /// Lädt die aktive Tour (bei Start der Seite und wenn sich die aktive Tour
  /// in den Einstellungen ändert).
  Future<void> _loadJourney() async {
    final id = widget.preferences.activeJourneyId;
    final journey = id == null ? null : await _journeyStorage.load(id);
    if (!mounted) return;
    setState(() => _journey = (journey != null && journey.status == JourneyStatus.active) ? journey : null);
  }

  /// Passt die laufenden Sensoren an die aktuelle Slot-Belegung an (bei
  /// Start und bei jedem Profil-/Belegungswechsel).
  void _syncRequirements() {
    if (widget.preferences.activeJourneyId != _journey?.id) unawaited(_loadJourney());
    final profile = widget.preferences.userProfile;
    _live.setRequirements(
      profile == null ? <SlotType>{} : widget.preferences.slotsFor(profile).toSet(),
    );
  }

  @override
  void dispose() {
    widget.preferences.removeListener(_syncRequirements);
    _recordingSubscription?.cancel();
    _live.dispose();
    WakelockPlus.disable();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListenableBuilder(
        listenable: Listenable.merge([widget.preferences, _live]),
        builder: (context, _) {
          final profile = widget.preferences.userProfile;
          return Row(
            children: [
              _buildProfileRail(context, profile),
              const VerticalDivider(width: 1),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: profile == null ? _buildHint(context) : _buildContent(context, profile),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  // ==== Profil-Leiste ====

  /// Vertikale Leiste links, unten darunter der Aufzeichnungs-Indikator
  /// (roter Punkt bzw. Pause-Symbol, nur bei laufender/pausierter
  /// Aufzeichnung; Antippen öffnet den Karten-Tab). Die Umhüllung des
  /// Rails aus SingleChildScrollView/IntrinsicHeight ist das in der
  /// Flutter-Dokumentation beschriebene Muster, damit die Leiste auf sehr
  /// niedrigen Displays scrollt statt überzulaufen.
  Widget _buildProfileRail(BuildContext context, UserProfile? selected) {
    return SizedBox(
      width: 80,
      child: Column(
        children: [
          Expanded(child: _buildProfileRailButtons(context, selected)),
          RecordingIndicator(
            service: widget.recordingService,
            onTap: () => widget.onOpenTab(_tabTrack),
          ),
        ],
      ),
    );
  }

  /// Beschriftung eines Profils in der Leiste. Werden die Etappen auf der
  /// Karte nach Profil eingefärbt (Einstellungen → Anzeige → Touren), liegt
  /// die Profilfarbe als blasser Hintergrund hinter dem Text - so sieht man
  /// schon hier, in welcher Farbe das Profil später erscheint. Bei der
  /// Einfärbung "Je Etappe" bleibt der Text ohne Hintergrund.
  Widget _buildProfileLabel(UserProfile profile) {
    final text = Text(
      profile.shortLabel,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.fade,
    );
    if (widget.preferences.journeyLegColorMode != JourneyLegColorMode.perProfile || !widget.preferences.showProfileColorOnStart) {
      return text;
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: widget.preferences.profileColor(profile).withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        child: text,
      ),
    );
  }

  Widget _buildProfileRailButtons(BuildContext context, UserProfile? selected) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: IntrinsicHeight(
            child: NavigationRail(
              selectedIndex: selected?.index,
              onDestinationSelected: (index) => widget.preferences.setUserProfile(UserProfile.values[index]),
              labelType: NavigationRailLabelType.all,
              destinations: [
                for (final profile in UserProfile.values)
                  NavigationRailDestination(
                    icon: Icon(profile.icon),
                    // Bewusst normales Text-Widget (kurze Einzeiler in
                    // beengtem Layout, siehe README Abschnitt 13).
                    label: _buildProfileLabel(profile),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ==== Inhalt ====

  Widget _buildHint(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.touch_app, size: 56, color: theme.colorScheme.primary),
            const SizedBox(height: 16),
            AutoHyphenatingText(
              'Wie bist du unterwegs?',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            AutoHyphenatingText(
              'Wähle links dein Profil - die Anzeigen auf dieser Seite und '
              'die Einheit des Tempos passen sich daran an.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context, UserProfile profile) {
    return _buildGrid(context, profile);
  }

  /// Wählt anhand der Einstellung (und bei "Automatisch" anhand der
  /// Breite des Kachelbereichs) das ein- oder zweispaltige Layout.
  Widget _buildGrid(BuildContext context, UserProfile profile) {
    final slots = widget.preferences.slotsFor(profile);
    if (slots.isEmpty) {
      return Center(
        child: AutoHyphenatingText(
          'Für dieses Profil sind keine Anzeigen belegt. Unter Einstellungen '
          '→ Start lassen sich welche hinzufügen.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final oneColumn = switch (widget.preferences.startGridColumns) {
          StartGridColumns.one => true,
          StartGridColumns.two => false,
          StartGridColumns.auto => constraints.maxWidth < StartGridColumns.autoTwoColumnMinWidth,
        };
        return oneColumn ? _buildSingleColumn(context, profile, slots, constraints) : _buildTwoColumns(context, profile, slots, constraints);
      },
    );
  }

  double _compactHeightOf(BuildContext context, SlotType slot) {
    final base = switch (slot) {
      SlotType.position => _compactTallTileHeight,
      SlotType.mapPreset => _compactMapTileHeight,
      _ => _compactTileHeight,
    };
    // Faktor der Systemschrift (S23 Ultra: oft > 1.0)
    final scale = (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1.0, 1.6).toDouble();
    return base * scale;
  }

  /// Eine Spalte: flache Kacheln für Textwerte, die Kompassrose erhält den
  /// verbleibenden Platz (mindestens 200, höchstens 380 dp) - ist kein
  /// Kompass belegt, bleiben die Kacheln flach und die Seite scrollt bei
  /// Bedarf.
  Widget _buildSingleColumn(
    BuildContext context,
    UserProfile profile,
    List<SlotType> slots,
    BoxConstraints constraints,
  ) {
    const spacing = 8.0;
    var fixedSum = 0.0;
    for (final slot in slots) {
      if (slot != SlotType.compass) fixedSum += _compactHeightOf(context, slot);
    }
    final remaining = constraints.maxHeight - fixedSum - spacing * (slots.length - 1);
    final maxCompass = math.min(constraints.maxWidth, 700.0);
    final compassHeight = math.min(maxCompass, math.max(200.0, remaining));
    // final compassHeight = math.min(380.0, math.max(200.0, remaining));

    return SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: constraints.maxHeight),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < slots.length; i++)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : spacing),
                child: slots[i] == SlotType.compass
                    ? SizedBox(
                        height: compassHeight,
                        child: _buildSlot(context, profile, slots[i], compact: false),
                      )
                    : ConstrainedBox(
                        constraints: BoxConstraints(minHeight: _compactHeightOf(context, slots[i])),
                        child: _buildSlot(context, profile, slots[i], compact: true),
                      ),
              ),
          ],
        ),
      ),
    );
  }

  /// Zwei Spalten; die Kachelhöhe richtet sich nach dem verfügbaren Platz
  /// (mindestens 130 dp, sonst scrollt die Seite).
  Widget _buildTwoColumns(
    BuildContext context,
    UserProfile profile,
    List<SlotType> slots,
    BoxConstraints constraints,
  ) {
    const spacing = 8.0;
    final minTileHeight = 130.0 * (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1.0, 1.6);
    final rows = (slots.length / 2).ceil();
    final fitted = (constraints.maxHeight - spacing * (rows - 1)) / rows;
    final tileHeight = math.max(minTileHeight, fitted);

    return SingleChildScrollView(
      child: Column(
        children: [
          for (var row = 0; row < rows; row++)
            Padding(
              padding: EdgeInsets.only(top: row == 0 ? 0 : spacing),
              child: SizedBox(
                height: tileHeight,
                child: Row(
                  children: [
                    Expanded(child: _buildSlot(context, profile, slots[row * 2], compact: false)),
                    if (row * 2 + 1 < slots.length) ...[
                      const SizedBox(width: spacing),
                      Expanded(
                        child: _buildSlot(context, profile, slots[row * 2 + 1], compact: false),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSlot(
    BuildContext context,
    UserProfile profile,
    SlotType slot, {
    required bool compact,
  }) {
    switch (slot) {
      case SlotType.speed:
        return _buildSpeedTile(context, compact);
      case SlotType.steps:
        return _buildStepsTile(context, compact);
      case SlotType.course:
        return _buildCourseTile(context, compact);
      case SlotType.altitude:
        return _buildAltitudeTile(context, compact);
      case SlotType.pressure:
        return _buildPressureTile(context, compact);
      case SlotType.position:
        return _buildPositionTile(context, compact);
      case SlotType.compass:
        return _buildCompassTile(context);
      case SlotType.journey:
        return _buildJourneyTile(context, compact);
      case SlotType.mapPreset:
        return _buildMapPresetTile(context, profile, compact);
    }
  }

  // ==== Kachel-Rahmen ====

  /// Hinweis (Tooltip) an einer antippbaren Kachel - ohne Text unverändert.
  Widget _withTooltip(String? message, Widget child) => message == null ? child : Tooltip(message: message, child: child);

  /// Rahmen der hohen Kacheln: Kopfzeile (Symbol + Name) und beliebiger
  /// Inhalt.
  Widget _tile(
    BuildContext context, {
    required SlotType slot,
    required Widget child,
    VoidCallback? onTap,
    Widget? headerTrailing,
    String? tooltip,
  }) {
    final theme = Theme.of(context);
    final card = Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(slot.icon, size: 16, color: theme.colorScheme.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      slot.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium,
                    ),
                  ),
                  if (headerTrailing != null) ...[
                    const SizedBox(width: 6),
                    headerTrailing,
                  ],
                ],
              ),
              Expanded(child: child),
            ],
          ),
        ),
      ),
    );
    return _withTooltip(tooltip, card);
  }

  Widget _compactTile(
    BuildContext context, {
    required SlotType slot,
    Widget? trailing,
    Widget? footer,
    String? subtitle,
    bool subtitleIsError = false,
    int subtitleMaxLines = 3,
    int leftFlex = 5,
    int rightFlex = 5,
    VoidCallback? onTap,
    Widget? headerTrailing,
    String? tooltip,
  }) {
    final theme = Theme.of(context);
    final card = Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(slot.icon, color: theme.colorScheme.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: leftFlex,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(slot.label, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelLarge),
                            ),
                            if (headerTrailing != null) ...[
                              const SizedBox(width: 6),
                              headerTrailing,
                            ],
                          ],
                        ),
                        if (subtitle != null)
                          Text(
                            subtitle,
                            maxLines: subtitleMaxLines,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: subtitleIsError ? theme.colorScheme.error : null,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (trailing != null) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      flex: rightFlex,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: trailing,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              if (footer != null) ...[
                const SizedBox(height: 8),
                footer,
              ],
            ],
          ),
        ),
      ),
    );
    return _withTooltip(tooltip, card);
  }

  /// Großer Wert (optional mit kleinerer Einheit) - flach etwas kleiner.
  Widget _valueText(BuildContext context, String value, String? unit, {required bool compact}) {
    final theme = Theme.of(context);
    final base = compact ? theme.textTheme.headlineMedium : theme.textTheme.displaySmall;
    return Text.rich(
      TextSpan(
        text: value,
        style: base?.copyWith(fontWeight: FontWeight.bold),
        children: [
          if (unit != null) TextSpan(text: '\u202F$unit', style: theme.textTheme.titleMedium),
        ],
      ),
    );
  }

  /// Kachel mit einem großen Wert und einer Zeile dazu. Flach (einspaltig):
  /// Beschriftung samt Zeile links, Wert rechts. Hoch (zweispaltig): Wert
  /// mittig, Zeile darunter. [subtitleIsError] färbt die Zeile in der
  /// Fehlerfarbe.
  Widget _valueTile(
    BuildContext context, {
    required SlotType slot,
    required String value,
    required bool compact,
    String? unit,
    String? subtitle,
    bool subtitleIsError = false,
    VoidCallback? onTap,
    Widget? headerTrailing,
    String? tooltip,
  }) {
    if (compact) {
      return _compactTile(
        context,
        slot: slot,
        subtitle: subtitle,
        subtitleIsError: subtitleIsError,
        onTap: onTap,
        headerTrailing: headerTrailing,
        tooltip: tooltip,
        trailing: _valueText(context, value, unit, compact: true),
      );
    }
    final theme = Theme.of(context);
    return _tile(
      context,
      slot: slot,
      onTap: onTap,
      headerTrailing: headerTrailing,
      tooltip: tooltip,
      child: Column(
        children: [
          Expanded(
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: _valueText(context, value, unit, compact: false),
              ),
            ),
          ),
          if (subtitle != null)
            Text(
              subtitle,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: subtitleIsError ? theme.colorScheme.error : null,
              ),
            ),
        ],
      ),
    );
  }

  /// Hinweis, falls GPS-Daten wegen Standortdienst/Berechtigung fehlen -
  /// null, solange alles in Ordnung ist.
  String? get _locationProblem {
    switch (_live.locationState) {
      case LiveLocationState.checking:
      case LiveLocationState.ready:
        return null;
      case LiveLocationState.serviceDisabled:
        return 'Standortdienst aus';
      case LiveLocationState.denied:
        return 'Standort-Berechtigung fehlt';
      case LiveLocationState.deniedForever:
        return 'Berechtigung in den App-Einstellungen erteilen';
    }
  }

  // ==== Kacheln ====

  static String _signed(double v) => '${v > 0 ? '+' : ''}${_oneDecimal.format(v)}';

  /// Dialog zur manuellen Höhenkalibrierung (README Abschnitt 54, seit
  /// Abschnitt 61 hier statt auf der Kompass-Seite): Der Nutzer gibt eine
  /// bekannte Höhe (m ü. NN) ein, der Versatz zur aktuell angezeigten Höhe
  /// wird gespeichert. Bewusst normale Text-Widgets im AlertDialog (siehe
  /// README Abschnitt 13).
  Future<void> _openAltitudeCalibration() async {
    final shown = _live.altitudeMeters;
    final messenger = ScaffoldMessenger.of(context);
    if (shown == null) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            _live.altitudePending ? 'Die Höhe wird noch ermittelt - bitte kurz warten.' : 'Noch keine Höhe verfügbar.',
          ),
        ),
      );
      return;
    }
    final correction = AltitudeCorrection.instance;
    final currentOffset = widget.preferences.altitudeManualOffsetMeters;
    final controller = TextEditingController();

    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: const Text('Höhe kalibrieren'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Gib die tatsächliche Höhe deines Standorts ein (m ü. NN, z.B. von '
              'einem Höhenpunkt oder einer Karte). Am besten nach einigen Minuten '
              'im Freien.',
            ),
            const SizedBox(height: 12),
            Text('Angezeigt: ${_oneDecimal.format(shown)}\u202Fm'),
            Text(
              correction.hasMslCorrection
                  ? 'NN-Korrektur (Android): ${_signed(correction.mslCorrectionMeters)}\u202Fm'
                  : (correction.mslSupported ? 'NN-Korrektur (Android): noch nicht ermittelt' : 'NN-Korrektur (Android): erst ab Android 14'),
            ),
            Text('Manueller Versatz: ${_signed(currentOffset)}\u202Fm'),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
              decoration: const InputDecoration(
                labelText: 'Tatsächliche Höhe',
                suffixText: 'm',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop('cancel'),
            child: const Text('Abbrechen'),
          ),
          if (currentOffset != 0)
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop('reset'),
              child: const Text('Zurücksetzen'),
            ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop('apply'),
            child: const Text('Übernehmen'),
          ),
        ],
      ),
    );

    final text = controller.text;
    controller.dispose();
    if (!mounted || action == null || action == 'cancel') return;

    if (action == 'reset') {
      await widget.preferences.setAltitudeManualOffsetMeters(0);
      return;
    }
    final known = double.tryParse(text.trim().replaceAll(',', '.'));
    if (known == null || known < -500 || known > 9000) {
      messenger.showSnackBar(const SnackBar(content: Text('Ungültige Höhe.')));
      return;
    }
    // Angezeigt = Rohwert + currentOffset, gewünscht = known.
    await widget.preferences.setAltitudeManualOffsetMeters(known - shown + currentOffset);
  }

  Widget _buildSpeedTile(BuildContext context, bool compact) {
    final unit = widget.preferences.speedUnit;
    final ms = _live.speedMs;
    final problem = _locationProblem;
    final accuracyMs = _live.speedAccuracyMs;
    return _valueTile(
      context,
      slot: SlotType.speed,
      compact: compact,
      value: ms == null
          ? '-'
          : SpeedFormatter.format(
              speedMetersPerSecond: ms,
              displayValue: unit.fromMetersPerSecond(ms),
            ),
      unit: unit.symbol,
      subtitle: problem ??
          SpeedFormatter.formatAccuracy(
            accuracyMs == null ? null : unit.fromMetersPerSecond(accuracyMs),
            unit,
          ),
      subtitleIsError: problem != null,
      onTap: () => widget.onOpenTab(_tabTacho),
      tooltip: AppTooltips.openSpeed,
      headerTrailing: _buildStationaryIcon(),
    );
  }

  /// Stillstand-/Bewegungs-Symbol (früher in der Statuszeile): orange
  /// Pause = Stillstand erkannt, grünes Abspielen = in Bewegung, graues
  /// Symbol = unbekannt.
  Widget _buildStationaryIcon() {
    final stationary = _live.stationary;
    final IconData icon;
    final Color color;
    final String tooltip;
    if (stationary == null) {
      icon = Icons.remove_circle_outline;
      color = Colors.grey;
      tooltip = 'Bewegungszustand unbekannt';
    } else if (stationary) {
      icon = Icons.pause_circle;
      color = Colors.orange;
      tooltip = 'Stillstand erkannt';
    } else {
      icon = Icons.play_circle;
      color = Colors.green;
      tooltip = 'In Bewegung';
    }
    return Tooltip(message: tooltip, child: Icon(icon, size: 22, color: color));
  }

  /// Schritte-Kachel (README Abschnitt 72). Zählweise je nach Einstellung:
  /// ganztägig (Tageszahl, bei laufender Aufzeichnung deren Schritte in der
  /// Zeile darunter) oder nur während einer Aufzeichnung.
  Widget _buildStepsTile(BuildContext context, bool compact) {
    final steps = widget.stepService;
    final state = steps.state;

    if (state == StepSensorState.unavailable) {
      return _valueTile(
        context,
        slot: SlotType.steps,
        compact: compact,
        value: '-',
        subtitle: 'Kein Schrittsensor im Gerät',
      );
    }
    if (state == StepSensorState.permissionDenied || state == StepSensorState.permissionDeniedForever) {
      return _valueTile(
        context,
        slot: SlotType.steps,
        compact: compact,
        value: '-',
        subtitle: state == StepSensorState.permissionDeniedForever ? 'Antippen: in den App-Einstellungen erlauben' : 'Antippen: Zugriff auf Bewegung erlauben',
        onTap: () => unawaited(steps.requestPermission()),
        tooltip: AppTooltips.stepPermission,
      );
    }
    if (state == StepSensorState.checking) {
      return _valueTile(
        context,
        slot: SlotType.steps,
        compact: compact,
        value: '…',
        subtitle: 'wird ermittelt',
      );
    }

    String fmt(int? v) => v == null ? '…' : TrackFormatter.formatSteps(v);
    final session = steps.sessionSteps;

    if (widget.preferences.stepCountMode == StepCountMode.recording) {
      if (!steps.sessionActive) {
        return _valueTile(
          context,
          slot: SlotType.steps,
          compact: compact,
          value: '-',
          subtitle: 'Zählt nur während einer Aufzeichnung',
          onTap: _showStepDebug,
          tooltip: AppTooltips.stepDiagnostics,
        );
      }
      return _valueTile(
        context,
        slot: SlotType.steps,
        compact: compact,
        value: fmt(session),
        subtitle: 'Seit Start der Aufzeichnung',
        onTap: _showStepDebug,
        tooltip: AppTooltips.stepDiagnostics,
      );
    }

    final String note;
    switch (steps.todayBaselineKind) {
      case StepBaselineKind.midnight:
        note = 'Heute';
      case StepBaselineKind.sinceBoot:
        note = 'Heute (seit Neustart des Geräts)';
      case StepBaselineKind.firstReading:
        note = 'Heute (ab erster Messung)';
      case null:
        note = 'wird ermittelt';
    }
    return _valueTile(
      context,
      slot: SlotType.steps,
      compact: compact,
      value: fmt(steps.stepsToday),
      subtitle: session != null ? 'Aufzeichnung: ${TrackFormatter.formatSteps(session)}' : note,
      onTap: _showStepDebug,
      tooltip: AppTooltips.stepDiagnostics,
    );
  }

  /// Diagnose für die Fehlersuche: Antippen der Schritte-Kachel zeigt, welche
  /// Sensor-Meldungen angekommen sind.
  void _showStepDebug() {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(widget.stepService.debugSummary), duration: const Duration(seconds: 12)),
    );
  }

  Widget _buildCourseTile(BuildContext context, bool compact) {
    final course = _live.courseDegrees;
    final problem = _locationProblem;
    return _valueTile(
      context,
      slot: SlotType.course,
      compact: compact,
      value: course == null ? '-' : '${_noDecimal.format(course)}°',
      subtitle: problem ?? (course == null ? 'GPS-Kurs erst ab ca.\u202F4\u202Fkm/h' : null),
      subtitleIsError: problem != null,
    );
  }

  Widget _buildAltitudeTile(BuildContext context, bool compact) {
    final altitude = _live.altitudeMeters;
    final problem = _locationProblem;
    final String value;
    final String? subtitle;
    if (altitude != null) {
      value = (_live.altitudeFromBarometer ? _oneDecimal : _noDecimal).format(altitude);
      subtitle = 'ü. NN';
    } else if (_live.altitudePending) {
      value = '…';
      subtitle = 'wird ermittelt';
    } else {
      value = '-';
      subtitle = 'nicht verfügbar';
    }
    return _valueTile(
      context,
      slot: SlotType.altitude,
      compact: compact,
      value: value,
      unit: altitude != null ? 'm' : null,
      subtitle: problem ?? subtitle,
      subtitleIsError: problem != null,
      onTap: _openAltitudeCalibration,
      tooltip: AppTooltips.calibrateAltitude,
      headerTrailing: Tooltip(
        message: AppTooltips.calibrateAltitude,
        child: Icon(Icons.tune, size: 18, color: Theme.of(context).colorScheme.primary),
      ),
    );
  }

  Widget _buildPressureTile(BuildContext context, bool compact) {
    final reading = _live.pressure;
    if (reading == null) {
      return _valueTile(
        context,
        slot: SlotType.pressure,
        compact: compact,
        value: '-',
        subtitle: 'nicht verfügbar',
      );
    }
    final category = reading.category;
    return _valueTile(
      context,
      slot: SlotType.pressure,
      compact: compact,
      value: _oneDecimal.format(reading.hPa),
      unit: 'hPa',
      subtitle: category == null ? 'Trend: sammle Daten …' : '${category.arrow}\u202F${category.label}',
    );
  }

  Widget _buildPositionTile(BuildContext context, bool compact) {
    final theme = Theme.of(context);
    final lat = _live.latitude;
    final lon = _live.longitude;
    final problem = _locationProblem;

    if (lat == null || lon == null) {
      return _valueTile(
        context,
        slot: SlotType.position,
        compact: compact,
        value: '-',
        subtitle: problem ?? 'nicht verfügbar',
        subtitleIsError: problem != null,
      );
    }

    // "Breite: " / "Länge: " / "Position: " weglassen - die Kachel ist
    // schmal, die Zeilen sind auch so eindeutig (N/S bzw. O/W, UTM-Zone).
    final lines = [
      for (final line in CoordinateFormatter.formatPosition(
        lat,
        lon,
        widget.preferences.positionDisplayFormat,
      ))
        line.contains(': ') ? line.substring(line.indexOf(': ') + 2) : line,
    ];
    final accuracy = _live.positionAccuracyMeters;
    final accuracyText = accuracy == null ? 'Genauigkeit unbekannt' : 'Genauigkeit ±\u202F${_noDecimal.format(accuracy)}\u202Fm';
    final lineStyle = (compact ? theme.textTheme.titleMedium : theme.textTheme.titleLarge)?.copyWith(fontWeight: FontWeight.bold);
    final linesColumn = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: compact ? CrossAxisAlignment.end : CrossAxisAlignment.center,
      children: [for (final line in lines) Text(line, style: lineStyle)],
    );

    if (compact) {
      return _compactTile(
        context,
        slot: SlotType.position,
        subtitle: accuracyText,
        trailing: linesColumn,
      );
    }

    return _tile(
      context,
      slot: SlotType.position,
      child: Column(
        children: [
          Expanded(
            child: Center(
              child: FittedBox(fit: BoxFit.scaleDown, child: linesColumn),
            ),
          ),
          Text(accuracyText, textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }

  /// Die Kompass-Kachel ist in beiden Layouts hoch: Im einspaltigen
  /// Layout bekommt sie den übrigen Platz der Seite (siehe
  /// [_buildSingleColumn]), die Rose erscheint dadurch größer.
  Widget _buildCompassTile(BuildContext context) {
    final theme = Theme.of(context);
    if (!_live.compassSupported) {
      return _tile(
        context,
        slot: SlotType.compass,
        child: Center(
          child: Text(
            'Kein Kompass-Sensor',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium,
          ),
        ),
      );
    }
    return _tile(
      context,
      slot: SlotType.compass,
      onTap: () => widget.onOpenTab(_tabCompass),
      tooltip: AppTooltips.openCompass,
      child: Column(
        children: [
          // Nur die Rose (nicht die ganze Seite) reagiert auf die bis zu
          // 20 Peilungs-Updates pro Sekunde.
          Expanded(
            child: Center(
              child: ValueListenableBuilder<double?>(
                valueListenable: _live.compassHeading,
                builder: (context, heading, _) => CompassDial(headingDegrees: heading ?? 0),
              ),
            ),
          ),
          ValueListenableBuilder<double?>(
            valueListenable: _live.compassHeading,
            builder: (context, heading, _) => Text(
              _live.compassDisturbed ? 'Kompass gestört' : (heading == null ? '-' : '${_noDecimal.format(heading)}°'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: _live.compassDisturbed ? theme.colorScheme.error : null,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Tag der Tour (Kalendertage seit dem Start, der Starttag ist Tag 1).
  int _tourDay(Journey journey) {
    final start = DateTime.utc(journey.startTime.year, journey.startTime.month, journey.startTime.day);
    final now = DateTime.now();
    final today = DateTime.utc(now.year, now.month, now.day);
    return today.difference(start).inDays + 1;
  }

  Future<void> _openJourney(Journey journey) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => JourneyDetailPage(journey: journey, preferences: widget.preferences),
      ),
    );
    if (!mounted) return;
    await _loadJourney();
  }

  /// Tour-Kachel (README Abschnitt 72ff.): Strecke der aktiven Tour, dazu Name,
  /// Tag, Etappenzahl und - während einer Etappe - "Etappe läuft". Antippen
  /// öffnet die Tour; ohne aktive Tour führt es zur Karte, wo sich eine Tour
  /// starten lässt. Die Strecke zählt nur Etappen im Profil der Tour (wie auf
  /// der Detailseite) und folgt deren Einheiten (sm bei Segeln).
  Widget _buildJourneyTile(BuildContext context, bool compact) {
    final journey = _journey;
    if (journey == null) {
      return _valueTile(
        context,
        slot: SlotType.journey,
        compact: compact,
        value: '-',
        subtitle: 'Keine aktive Tour',
        onTap: () => widget.onOpenTab(_tabTrack),
        tooltip: AppTooltips.openMap,
      );
    }
    final legs = journey.legs.length;
    final recording = widget.recordingService.state != RecordingState.idle && widget.recordingService.journeyId == journey.id;
    final subtitle = [
      journey.name,
      'Tag\u202F${_tourDay(journey)}',
      // legs == 1 ? 'bisher 1\u202FEtappe' : 'bisher $legs\u202FEtappen',
      if (recording) '${legs + 1}. Etappe läuft' else 'keine aktive Aufzeichnung',
    ].join('\n');
    return _valueTile(
      context,
      slot: SlotType.journey,
      compact: compact,
      value: TrackFormatter.formatDistance(journey.totalDistanceMeters, nautical: journey.profile == UserProfile.sailor),
      subtitle: subtitle,
      onTap: () => _openJourney(journey),
      tooltip: AppTooltips.journeyShow,
      headerTrailing: Icon(journey.profile.icon, size: 18, color: Theme.of(context).colorScheme.primary),
    );
  }

  Widget _buildMapPresetTile(BuildContext context, UserProfile profile, bool compact) {
    final theme = Theme.of(context);
    final prefs = widget.preferences;
    final description = prefs.mapPresetDescriptionFor(profile);
    // Aktualisieren-Button nur, solange das Camping-Overlay eingeblendet ist.
    final Widget? campingUpdate = prefs.campingEnabled ? CampingDataSection(preferences: prefs, compact: true) : null;

    if (compact) {
      return _compactTile(
        context,
        slot: SlotType.mapPreset,
        subtitle: description,
        subtitleMaxLines: 6,
        footer: campingUpdate,
      );
    }

    return _tile(
      context,
      slot: SlotType.mapPreset,
      child: Column(
        children: [
          Expanded(
            child: Center(
              child: Text(
                description,
                textAlign: TextAlign.center,
                maxLines: 5,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium,
              ),
            ),
          ),
          if (campingUpdate != null) ...[
            const SizedBox(height: 8),
            campingUpdate,
          ],
        ],
      ),
    );
  }
}
