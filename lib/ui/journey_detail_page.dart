import 'dart:async';
import 'dart:io';

import 'package:auto_hyphenating_text/auto_hyphenating_text.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/journey.dart';
import '../models/journey_entry.dart';
import '../models/recorded_track.dart';
import '../models/track_point.dart';
import '../models/user_profile.dart';
import '../services/app_preferences.dart';
import '../services/journey_storage_service.dart';
import '../services/track_import_export_service.dart';
import '../services/track_storage_service.dart';
import '../util/app_tooltips.dart';
import '../util/coordinate_formatter.dart';
import '../util/journey_colors.dart';
import '../util/track_formatter.dart';
import '../util/track_profile_calculator.dart';
import 'journey_entry_page.dart';
import 'journey_photo_viewer.dart';
import 'track_detail_page.dart';
import 'widgets/edit_leg_dialog.dart';
import 'widgets/journey_photo_thumb.dart';
import 'widgets/map_legend_button.dart';
import 'widgets/map_style_button.dart';
import 'widgets/map_tile_layers.dart';
import 'widgets/north_lock_button.dart';
import 'widgets/rename_track_dialog.dart';
import 'widgets/track_profile_charts.dart';

/// Eine geladene Etappe: die Kurzfassung aus der Journey, der zugehörige
/// Track (null, wenn er nicht mehr existiert), die für die Karte
/// ausgedünnten Punkte und die Linienfarbe.
class _LegData {
  final JourneyLeg leg;
  final RecordedTrack? track;
  final List<LatLng> points;
  final Color color;

  const _LegData(this.leg, this.track, this.points, this.color);
}

/// Detailansicht einer mehrteiligen Aufzeichnung (Journey), siehe
/// JourneyDetailPage-Konzept: Unterreiter "Karte" (alle Etappen
/// gemeinsam, je Etappe eine Farbe, Start- und Zielflagge) und "Details"
/// (Etappenliste, Profil-Diagramme über alle Etappen).
///
/// Aufbau und Kartenbedienung entsprechen TrackDetailPage. Die Etappen
/// bleiben normale Tracks: Antippen einer Etappe öffnet deren
/// TrackDetailPage, "Entfernen" löst sie nur aus der Journey (der Track
/// bleibt gespeichert).
///
/// Wird per Navigator.push von der Liste in TrackPage geöffnet und
/// liefert true, wenn die Journey gelöscht wurde.
class JourneyDetailPage extends StatefulWidget {
  final Journey journey;
  final AppPreferences preferences;

  const JourneyDetailPage({super.key, required this.journey, required this.preferences});

  @override
  State<JourneyDetailPage> createState() => _JourneyDetailPageState();
}

class _JourneyDetailPageState extends State<JourneyDetailPage> with SingleTickerProviderStateMixin {
  /// Höchstzahl der Punkte je Etappe auf der Karte bzw. insgesamt für die
  /// Profil-Diagramme - mehrtägige Journeys haben sonst schnell
  /// Zehntausende Punkte, die Karte und Berechnung unnötig verlangsamen.
  static const int _maxMapPointsPerLeg = 1500;
  static const int _maxProfilePoints = 4000;

  late final TabController _tabController = TabController(length: 2, vsync: this);
  final MapController _mapController = MapController();
  final JourneyStorageService _journeyStorage = JourneyStorageService();
  final TrackStorageService _trackStorage = TrackStorageService();
  final TrackImportExportService _importExportService = TrackImportExportService();
  StreamSubscription<MapEvent>? _mapEventSubscription;

  late Journey _journey = widget.journey;
  bool _loading = true;
  bool _mapReady = false;
  List<_LegData> _legs = const [];
  List<TrackProfilePoint> _profile = const [];

  // ignore: unintended_html_in_doc_comment
  /// Ordner der Fotos dieser Tour (journeys/<id>/photos).
  String? _photoDir;

  double _rotationDegrees = 0;
  bool _northLocked = true;

  @override
  void initState() {
    super.initState();
    _mapEventSubscription = _mapController.mapEventStream.listen((event) {
      if (!mounted) return;
      setState(() => _rotationDegrees = event.camera.rotation);
    });
    _load();
  }

  @override
  void dispose() {
    _mapEventSubscription?.cancel();
    _tabController.dispose();
    super.dispose();
  }

  /// Gleichmäßig ausgedünnte Kopie ([max] Elemente plus der letzte Punkt).
  static List<T> _thin<T>(List<T> list, int max) {
    if (list.length <= max) return list;
    final step = list.length / max;
    return [
      for (var i = 0; i < max; i++) list[(i * step).floor()],
      list.last,
    ];
  }

  /// (Neu) Laden: Journey aus dem Speicher (Etappen können zwischenzeitlich
  /// entfernt oder gelöscht worden sein) und die Tracks aller Etappen.
  Future<void> _load() async {
    final stored = await _journeyStorage.load(_journey.id);
    if (!mounted) return;
    if (stored == null) {
      Navigator.of(context).pop(true); // Journey existiert nicht mehr
      return;
    }

    final loaded = <_LegData>[];
    final allPoints = <TrackPoint>[];
    for (var i = 0; i < stored.legs.length; i++) {
      final leg = stored.legs[i];
      final track = await _trackStorage.load(leg.trackId);
      final latLngs = track == null ? <LatLng>[] : _thin([for (final p in track.points) LatLng(p.latitude, p.longitude)], _maxMapPointsPerLeg);
      final color = journeyLegColor(
        journey: stored,
        index: i,
        leg: leg,
        mode: widget.preferences.journeyLegColorMode,
        profileColor: widget.preferences.profileColor,
      );
      loaded.add(_LegData(leg, track, latLngs, color));
      // Profile (Höhe, Tempo, Steigung) nur über Etappen im Profil der
      // Aufzeichnung - wie die Gesamtwerte.
      if (track != null && stored.counts(leg)) allPoints.addAll(track.points);
    }
    if (!mounted) return;

    final profile = TrackProfileCalculator.compute(_thin(allPoints, _maxProfilePoints));
    final photoDir = (await _journeyStorage.photoDirectory(stored.id)).path;
    if (!mounted) return;
    setState(() {
      _photoDir = photoDir;
      _journey = stored;
      _legs = loaded;
      _profile = profile;
      _loading = false;
    });
  }

  LatLngBounds? _bounds() {
    final all = [for (final l in _legs) ...l.points];
    if (all.isEmpty) return null;
    var minLat = all.first.latitude, maxLat = all.first.latitude;
    var minLng = all.first.longitude, maxLng = all.first.longitude;
    for (final p in all) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLng) minLng = p.longitude;
      if (p.longitude > maxLng) maxLng = p.longitude;
    }
    return LatLngBounds(LatLng(minLat, minLng), LatLng(maxLat, maxLng));
  }

  void _fitToBounds() {
    final bounds = _bounds();
    if (bounds == null || !_mapReady) return;
    _mapController.fitCamera(
      CameraFit.bounds(bounds: bounds, padding: const EdgeInsets.all(48)),
    );
  }

  // ==== Aktionen ====

  Future<void> _handleRename() async {
    final newName = await showRenameTrackDialog(
      context,
      _journey.name,
      title: 'Umbenennen',
      label: 'Name',
    );
    if (newName == null || !mounted) return;
    final renamed = _journey.copyWith(name: newName);
    await _journeyStorage.save(renamed);
    if (!mounted) return;
    setState(() => _journey = renamed);
  }

  /// Exportiert die ganze Journey als eine GPX-Datei (je Etappe ein Track).
  Future<void> _handleExport() async {
    final exported = await _importExportService.exportJourney(_journey);
    if (!exported && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Es sind keine Track-Daten zum Exportieren vorhanden.')),
      );
    }
  }

  Future<void> _handleDelete() async {
    // Die aktive Journey wird über die Statuskarte der Karten-Seite beendet.
    if (widget.preferences.activeJourneyId == _journey.id) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Die aktive Tour bitte zuerst beenden.')),
      );
      return;
    }
    final legs = _journey.legs.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        // Normale Text-Widgets, siehe track_page.dart (_handleStop).
        title: const Text('Tour löschen?'),
        content: Text(
          '"${_journey.name}" wird gelöscht. '
          '${legs == 0 ? '' : (legs == 1 ? 'Die Etappe bleibt' : 'Die $legs Etappen bleiben')} '
          '${legs == 0 ? '' : 'als normale${legs == 1 ? 'r Track' : ' Tracks'} gespeichert.'}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Löschen'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _journeyStorage.delete(_journey.id);
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  // ==== Logbuch ====

  File _photoFile(String name) => File('${_photoDir ?? ''}/$name');

  void _openPhotos(BuildContext navContext, JourneyEntry entry, int index) {
    Navigator.of(navContext).push(
      MaterialPageRoute<void>(
        builder: (_) => JourneyPhotoViewer(
          files: [for (final name in entry.photoFiles) _photoFile(name)],
          initialIndex: index,
        ),
      ),
    );
  }

  /// Zeigt einen Eintrag (Zeit, Position, Text, Fotos) mit den Aktionen
  /// "Bearbeiten" und "Löschen".
  Future<void> _showEntry(JourneyEntry entry) async {
    final theme = Theme.of(context);
    final lat = entry.latitude;
    final lon = entry.longitude;
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(TrackFormatter.formatDateTime(entry.timestamp), style: theme.textTheme.titleMedium),
              if (lat != null && lon != null)
                Text(
                  CoordinateFormatter.formatPosition(lat, lon, widget.preferences.positionDisplayFormat).join('\n'),
                  style: theme.textTheme.bodySmall,
                ),
              if (entry.text.isNotEmpty) ...[
                const SizedBox(height: 12),
                SelectableText(entry.text, style: theme.textTheme.bodyLarge),
              ],
              if (entry.photoFiles.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < entry.photoFiles.length; i++)
                      JourneyPhotoThumb(
                        file: _photoFile(entry.photoFiles[i]),
                        size: 110,
                        onTap: () => _openPhotos(sheetContext, entry, i),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                children: [
                  TextButton.icon(
                    onPressed: () => Navigator.of(sheetContext).pop('edit'),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Bearbeiten'),
                  ),
                  TextButton.icon(
                    onPressed: () => Navigator.of(sheetContext).pop('delete'),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Löschen'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'edit') {
      await _editEntry(entry);
    } else if (action == 'delete') {
      await _deleteEntry(entry);
    }
  }

  Future<void> _editEntry(JourneyEntry entry) async {
    final result = await Navigator.of(context).push<JourneyEntryResult>(
      MaterialPageRoute(builder: (_) => JourneyEntryPage(journeyId: _journey.id, entry: entry)),
    );
    if (result == null || !mounted) return;
    await _journeyStorage.save(_journey.withEntry(entry.copyWith(text: result.text, photoFiles: result.photos)));
    if (!mounted) return;
    await _load();
  }

  Future<void> _deleteEntry(JourneyEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        // Normale Text-Widgets, siehe track_page.dart (_handleStop).
        title: const Text('Eintrag löschen?'),
        content: Text(
          entry.photoFiles.isEmpty
              ? 'Der Eintrag wird endgültig gelöscht.'
              : 'Der Eintrag und seine ${entry.photoFiles.length} '
                  '${entry.photoFiles.length == 1 ? 'Foto' : 'Fotos'} werden endgültig gelöscht.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Löschen'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _journeyStorage.deletePhotos(_journey.id, entry.photoFiles);
    await _journeyStorage.save(_journey.withoutEntry(entry.id));
    if (!mounted) return;
    await _load();
  }

  /// Abschnitt "Logbuch" der Details: Einträge chronologisch.
  List<Widget> _buildLogbook(BuildContext context) {
    final theme = Theme.of(context);
    return [
      AutoHyphenatingText('Logbuch', style: theme.textTheme.titleMedium),
      const SizedBox(height: 4),
      if (_journey.entries.isEmpty)
        AutoHyphenatingText(
          'Noch keine Einträge. Notizen und Fotos fügst du über die '
          'Statuskarte der laufenden Tour hinzu.',
          style: theme.textTheme.bodySmall,
        )
      else
        for (final entry in _journey.entries)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(entry.photoFiles.isEmpty ? Icons.sticky_note_2_outlined : Icons.photo_outlined),
            title: Text(
              entry.text.trim().isEmpty ? 'Foto' : entry.text.trim().split('\n').first,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              '${TrackFormatter.formatDateTime(entry.timestamp)}'
              '${entry.photoFiles.isEmpty ? '' : ' · ${entry.photoFiles.length} ${entry.photoFiles.length == 1 ? 'Foto' : 'Fotos'}'}',
            ),
            onTap: () => _showEntry(entry),
          ),
    ];
  }

  Future<void> _openLeg(RecordedTrack track) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => TrackDetailPage(track: track, preferences: widget.preferences),
      ),
    );
    // Die Etappe kann dort umbenannt oder gelöscht worden sein.
    if (!mounted) return;
    await _load();
  }

  /// Name, Profil und Farbe einer Etappe ändern. Name und Profil gelten auch
  /// für den Track selbst (damit sie nach dem Lösen aus der Aufzeichnung
  /// erhalten bleiben), die Farbe nur für die Aufzeichnung.
  Future<void> _editLeg(_LegData data) async {
    final leg = data.leg;
    final choice = await showEditLegDialog(
      context,
      name: leg.name,
      profile: _journey.profileOf(leg),
      colorValue: leg.colorValue,
    );
    if (choice == null || !mounted) return;
    await _journeyStorage.save(_journey.withLegEdited(
      leg.trackId,
      name: choice.name,
      profileName: choice.profile.name,
      colorValue: choice.colorValue,
      clearColor: choice.colorValue == null,
    ));
    final track = data.track;
    if (track != null) {
      await _trackStorage.save(track.copyWith(name: choice.name, profile: choice.profile.name));
    }
    if (!mounted) return;
    await _load();
  }

  /// Löst eine Etappe aus der Aufzeichnung: Sie bleibt als normaler Track in
  /// ihrem Aufzeichnungsprofil erhalten.
  Future<void> _removeLeg(_LegData data) async {
    final leg = data.leg;
    final profile = _journey.profileOf(leg);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        // Normale Text-Widgets, siehe track_page.dart (_handleStop).
        title: const Text('Etappe entfernen?'),
        content: Text(
          '"${leg.name}" wird zu einem normalen Track (Profil: ${profile.shortLabel}) '
          'und erscheint in der Liste "Tracks".',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Entfernen'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    // Das Profil geht mit: Der Track merkt sich es, auch wenn es bisher nur
    // in der Aufzeichnung stand.
    final track = data.track;
    if (track != null && track.profile != profile.name) {
      await _trackStorage.save(track.copyWith(profile: profile.name));
    }
    await _journeyStorage.save(_journey.withoutLeg(leg.trackId));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Etappe entfernt - sie ist jetzt ein normaler Track.')),
    );
    await _load();
  }

  // ==== Oberfläche ====

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: AutoHyphenatingText(_journey.name),
        actions: [
          IconButton(
            tooltip: AppTooltips.journeyExport,
            icon: const Icon(Icons.ios_share),
            onPressed: _handleExport,
          ),
          IconButton(
            tooltip: AppTooltips.journeyRename,
            icon: const Icon(Icons.edit_outlined),
            onPressed: _handleRename,
          ),
          IconButton(
            tooltip: AppTooltips.journeyDelete,
            icon: const Icon(Icons.delete_outline),
            onPressed: _handleDelete,
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: 'Karte'),
            Tab(text: 'Details'),
          ],
        ),
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: widget.preferences,
          builder: (context, _) => _buildBody(context),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_journey.legs.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: AutoHyphenatingText(
            'Diese Tour enthält noch keine Etappe.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return TabBarView(
      controller: _tabController,
      children: [
        _buildMapTab(context),
        _buildDetailsTab(context),
      ],
    );
  }

  bool get _nautical => _journey.profile == UserProfile.sailor;

  Widget _buildMapTab(BuildContext context) {
    final bounds = _bounds();
    if (bounds == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: AutoHyphenatingText(
            'Die Tracks dieser Etappen sind nicht mehr vorhanden.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    final scheme = Theme.of(context).colorScheme;
    final nauticalMode = widget.preferences.mapNauticalMode;
    final legendBottom = !widget.preferences.mapStyle.alwaysVisibleAttribution ? 12.0 : (nauticalMode || widget.preferences.routeOverlay.isActive ? 56.0 : 36.0);

    // Etappen mit Punkten, in Reihenfolge.
    final drawn = [
      for (final l in _legs)
        if (l.points.isNotEmpty) l,
    ];
    final first = drawn.first.points.first;
    final last = drawn.last.points.last;

    return Column(
      children: [
        Expanded(
          child: Stack(
            children: [
              FlutterMap(
                mapController: _mapController,
                options: MapOptions(
                  initialCenter: first,
                  initialZoom: 12,
                  interactionOptions: InteractionOptions(
                    flags: _northLocked ? InteractiveFlag.all & ~InteractiveFlag.rotate : InteractiveFlag.all,
                  ),
                  onMapReady: () {
                    _mapReady = true;
                    WidgetsBinding.instance.addPostFrameCallback((_) => _fitToBounds());
                  },
                ),
                children: [
                  ...buildMapTileLayers(
                    nauticalMode: nauticalMode,
                    mapStyle: widget.preferences.mapStyle,
                    routeOverlay: widget.preferences.routeOverlay,
                  ),
                  PolylineLayer(
                    polylines: [
                      // Dünne Verbindung zwischen Etappenende und
                      // nächstem Etappenanfang (Liegezeit, zählt nicht zur
                      // Strecke).
                      for (var i = 1; i < drawn.length; i++)
                        Polyline(
                          points: [drawn[i - 1].points.last, drawn[i].points.first],
                          strokeWidth: 2,
                          color: scheme.onSurface.withValues(alpha: 0.4),
                        ),
                      for (final l in drawn) Polyline(points: l.points, strokeWidth: 5, color: l.color),
                    ],
                  ),
                  MarkerLayer(
                    markers: [
                      // Etappenenden (außer dem Ende der letzten Etappe).
                      for (var i = 0; i < drawn.length - 1; i++)
                        Marker(
                          point: drawn[i].points.last,
                          width: 16,
                          height: 16,
                          child: Container(
                            decoration: BoxDecoration(
                              color: drawn[i].color,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 2),
                            ),
                          ),
                        ),
                      Marker(
                        point: first,
                        width: 28,
                        height: 28,
                        child: Icon(Icons.trip_origin, color: scheme.primary, size: 28),
                      ),
                      Marker(
                        point: last,
                        width: 28,
                        height: 28,
                        child: Icon(Icons.flag, color: scheme.primary, size: 28),
                      ),
                      // Logbuch-Einträge mit Position: Antippen zeigt den Eintrag.
                      for (final entry in _journey.entries)
                        if (entry.latitude != null && entry.longitude != null)
                          Marker(
                            point: LatLng(entry.latitude!, entry.longitude!),
                            width: 32,
                            height: 32,
                            child: GestureDetector(
                              onTap: () => _showEntry(entry),
                              child: Icon(Icons.sticky_note_2, color: scheme.tertiary, size: 28),
                            ),
                          ),
                    ],
                  ),
                ],
              ),
              Positioned(
                top: 12,
                right: 12,
                child: MapStyleButton(preferences: widget.preferences),
              ),
              Positioned(
                left: 12,
                bottom: legendBottom,
                child: MapLegendButton(preferences: widget.preferences),
              ),
              Positioned(
                top: 68,
                right: 12,
                child: NorthLockButton(
                  rotationDegrees: _rotationDegrees,
                  locked: _northLocked,
                  onToggle: () {
                    setState(() {
                      _northLocked = !_northLocked;
                      if (_northLocked) _mapController.rotate(0);
                    });
                  },
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: _buildStatsCard(context),
        ),
      ],
    );
  }

  Widget _buildStatsCard(BuildContext context) {
    final end = _journey.endTime;
    final period = end == null ? '${TrackFormatter.formatDateTime(_journey.startTime)} - noch aktiv' : '${TrackFormatter.formatDateTime(_journey.startTime)} - ${TrackFormatter.formatDateTime(end)}';
    final distance = _journey.totalDistanceMeters;
    final duration = _journey.totalDuration;
    final steps = _journey.totalSteps;

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AutoHyphenatingText(period, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _buildStat(context, 'Etappen', '${_journey.legs.length}'),
                _buildStat(context, 'Distanz', TrackFormatter.formatDistance(distance, nautical: _nautical)),
                _buildStat(context, 'Dauer', TrackFormatter.formatDuration(duration)),
                _buildStat(context, 'Ø-Tempo', TrackFormatter.formatAverageSpeed(distance, duration, nautical: _nautical)),
                if (steps != null) _buildStat(context, 'Schritte', TrackFormatter.formatSteps(steps)),
              ],
            ),
            if (_journey.hasExcludedLegs) ...[
              const SizedBox(height: 6),
              AutoHyphenatingText(
                'Strecke, Dauer und Tempo zählen nur Etappen im Profil dieser Tour.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStat(BuildContext context, String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        AutoHyphenatingText(label, style: Theme.of(context).textTheme.labelSmall),
        AutoHyphenatingText(value, style: Theme.of(context).textTheme.titleMedium),
      ],
    );
  }

  /// Unterreiter "Details": Etappenliste und darunter die Profil-Diagramme
  /// über alle Etappen.
  Widget _buildDetailsTab(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Das Profil, in dem die ganze Tour betrachtet wird (Symbol,
        // Einheiten, Gesamtwerte).
        Row(
          children: [
            Icon(_journey.profile.icon, color: widget.preferences.profileColor(_journey.profile)),
            const SizedBox(width: 8),
            Expanded(
              child: AutoHyphenatingText(
                'Profil: ${_journey.profile.shortLabel}',
                style: theme.textTheme.titleMedium,
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        AutoHyphenatingText(
          'Strecke, Dauer und Tempo der Tour beziehen sich auf dieses Profil.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        AutoHyphenatingText('Etappen', style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        for (var i = 0; i < _legs.length; i++) _buildLegTile(context, i, _legs[i]),
        const SizedBox(height: 24),
        ..._buildLogbook(context),
        const SizedBox(height: 24),
        AutoHyphenatingText('Profile über alle Etappen', style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        AutoHyphenatingText(
          'Die Liegezeiten zwischen den Etappen sind in der Strecke enthalten. '
          'Bei sehr langen Aufzeichnungen sind die Kurven vereinfacht.'
          '${_journey.hasExcludedLegs ? ' Etappen in anderen Profilen sind nicht eingerechnet.' : ''}',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        TrackProfileCharts(profile: _profile, nautical: _nautical),
      ],
    );
  }

  Widget _buildLegTile(BuildContext context, int index, _LegData data) {
    final leg = data.leg;
    final track = data.track;
    final profile = _journey.profileOf(leg);
    final nautical = profile == UserProfile.sailor;
    final subtitle = '${TrackFormatter.formatDateTime(leg.startTime)} · '
        '${TrackFormatter.formatDistance(leg.distanceMeters, nautical: nautical)} · '
        '${TrackFormatter.formatDuration(Duration(seconds: leg.durationSeconds))}'
        '${_journey.counts(leg) ? '' : ' · nicht eingerechnet'}'
        '${track == null ? ' · Track fehlt' : ''}';

    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        radius: 14,
        backgroundColor: data.color,
        child: Text('${index + 1}', style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
      ),
      title: Row(
        children: [
          Icon(profile.icon, size: 18),
          const SizedBox(width: 6),
          Expanded(child: Text(leg.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
        ],
      ),
      subtitle: Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: PopupMenuButton<String>(
        tooltip: AppTooltips.legMenu,
        onSelected: (value) {
          if (value == 'edit') {
            _editLeg(data);
          } else {
            _removeLeg(data);
          }
        },
        itemBuilder: (_) => const [
          PopupMenuItem<String>(value: 'edit', child: Text('Bearbeiten …')),
          PopupMenuItem<String>(value: 'remove', child: Text('Aus Tour entfernen')),
        ],
      ),
      onTap: track == null ? null : () => _openLeg(track),
    );
  }
}
