import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';

import '../services/ride_merge_service.dart';
import '../services/ride_service.dart';
import '../services/settings_service.dart';
import '../theme/app_theme.dart';
import '../utils/gpx_exporter.dart';
import '../widgets/ride_map_widgets.dart';
import 'ride_details_page.dart';

class CommuteStackPage extends StatefulWidget {
  final Map<String, dynamic> stack;
  final VoidCallback? onChanged;

  const CommuteStackPage({
    super.key,
    required this.stack,
    this.onChanged,
  });

  @override
  State<CommuteStackPage> createState() => _CommuteStackPageState();
}

class _CommuteStackPageState extends State<CommuteStackPage> {
  late Map<String, dynamic> _stack;
  late List<Map<String, dynamic>> _runs;
  final MapController _mapController = MapController();
  int? _highlightedIndex;

  @override
  void initState() {
    super.initState();
    _stack = Map<String, dynamic>.from(widget.stack);
    _runs = ((_stack['runs'] as List?) ?? [])
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();

    WidgetsBinding.instance.addPostFrameCallback((_) => _fitAllBounds());
  }

  void _fitAllBounds() {
    final allPts = <LatLng>[];
    for (final r in _runs) {
      allPts.addAll(RideExportHelper.parseRoutePoints(r['route']));
    }
    if (allPts.isEmpty) {
      allPts.addAll(RideExportHelper.parseRoutePoints(_stack['anchorRoute']));
    }
    if (allPts.isEmpty) return;
    if (allPts.length == 1) {
      _mapController.move(allPts.first, 15.0);
      return;
    }

    final minLat = allPts.map((p) => p.latitude).reduce(min);
    final maxLat = allPts.map((p) => p.latitude).reduce(max);
    final minLng = allPts.map((p) => p.longitude).reduce(min);
    final maxLng = allPts.map((p) => p.longitude).reduce(max);
    if (minLat == maxLat && minLng == maxLng) {
      _mapController.move(allPts.first, 15.0);
      return;
    }

    _mapController.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds(LatLng(minLat, minLng), LatLng(maxLat, maxLng)),
        padding: const EdgeInsets.all(42),
      ),
    );
  }

  static int _parseDurationSeconds(String? raw) {
    if (raw == null) return 0;
    final parts = raw.split(':');
    if (parts.length != 3) return 0;
    return (int.tryParse(parts[0]) ?? 0) * 3600 +
        (int.tryParse(parts[1]) ?? 0) * 60 +
        (int.tryParse(parts[2]) ?? 0);
  }

  int? _findFastestRunIndex() {
    if (_runs.isEmpty) return null;
    int? bestIdx;
    int bestSecs = 1 << 30;
    for (int i = 0; i < _runs.length; i++) {
      final secs = _parseDurationSeconds(_runs[i]['duration'] as String?);
      if (secs > 0 && secs < bestSecs) {
        bestSecs = secs;
        bestIdx = i;
      }
    }
    return bestIdx;
  }

  @override
  Widget build(BuildContext context) {
    final name = (_stack['name'] as String?) ?? 'Commute Stack';
    final fastestIdx = _findFastestRunIndex();
    final activeIdx = _highlightedIndex ?? fastestIdx ?? 0;

    double totalDist = 0.0;
    int totalSecs = 0;
    double bestTop = 0.0;
    for (final r in _runs) {
      totalDist += ((r['distance'] ?? r['totalDistance']) as num?)?.toDouble() ?? 0.0;
      totalSecs += _parseDurationSeconds(r['duration'] as String?);
      final spd = (r['topSpeed'] as num?)?.toDouble() ?? 0.0;
      if (spd > bestTop) bestTop = spd;
    }
    final avgDistKm = _runs.isEmpty ? 0.0 : (totalDist / _runs.length) / 1000.0;
    final avgSecs = _runs.isEmpty ? 0 : (totalSecs ~/ _runs.length);
    final avgDurText = '${avgSecs ~/ 60}m ${avgSecs % 60}s';
    final fastestTimeText = fastestIdx != null
        ? (_runs[fastestIdx]['duration'] as String? ?? '—')
        : '—';

    return Scaffold(
      backgroundColor: SwiftTheme.bgBase,
      appBar: AppBar(
        title: Text(
          name.toUpperCase(),
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
        ),
        backgroundColor: SwiftTheme.surface,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: Icon(Icons.edit_outlined, color: SwiftTheme.accent),
            tooltip: 'Rename Stack',
            onPressed: _renameStackDialog,
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, color: Colors.white70),
            color: SwiftTheme.surfaceElevated,
            onSelected: (v) async {
              if (v == 'unbundle_all') {
                await RideMergeService.instance.unbundleAllFromStack(_stack);
                widget.onChanged?.call();
                if (!context.mounted) return;
                Navigator.pop(context);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'unbundle_all',
                child: Row(
                  children: [
                    Icon(Icons.call_split, color: Colors.white70, size: 18),
                    SizedBox(width: 10),
                    Text(
                      'Unbundle All to Logs',
                      style: TextStyle(color: Colors.white),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: const BoxDecoration(
              color: SwiftTheme.surface,
              border: Border(bottom: BorderSide(color: SwiftTheme.borderSubtle)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _statCol('RUNS', '${_runs.length}'),
                _statCol('AVG DIST', '${avgDistKm.toStringAsFixed(1)} km'),
                _statCol('AVG TIME', avgDurText),
                _statCol('FASTEST', fastestTimeText),
              ],
            ),
          ),
          SizedBox(
            height: 260,
            child: _buildOverlayMap(activeIdx),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            color: SwiftTheme.surfaceCard,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'SUPERIMPOSED RUNS (${_runs.length})',
                        style: TextStyle(
                          color: SwiftTheme.accent,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.1,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Top Peak: ${bestTop.toStringAsFixed(0)} km/h',
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: SwiftTheme.accent,
                    backgroundColor: SwiftTheme.accent.withValues(alpha: 0.12),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    minimumSize: Size.zero,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: _showAddRidesSheet,
                  icon: const Icon(Icons.playlist_add, size: 16),
                  label: const Text(
                    'ADD RUNS',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _runs.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 24),
                      child: Text(
                        'Bundle shell active — new matching commutes will refill this stack automatically, or tap ADD RUNS.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white54, fontSize: 13),
                      ),
                    ),
                  )
                : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
              itemCount: _runs.length,
              itemBuilder: (context, index) {
                final run = _runs[index];
                final isHighlighted = index == activeIdx;
                final isFastest = index == fastestIdx;
                final distKm =
                    (((run['distance'] ?? run['totalDistance']) as num?)
                                ?.toDouble() ??
                            0.0) /
                        1000.0;
                final dateStr =
                    (run['date'] ?? run['startTime']) as String? ?? '';
                final dt = DateTime.tryParse(dateStr);

                return GestureDetector(
                  onTap: () => setState(() => _highlightedIndex = index),
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(14),
                    decoration: SwiftTheme.cardDecoration(
                      color: SwiftTheme.surfaceCard,
                      borderColor: isHighlighted
                          ? SwiftTheme.accent
                          : SwiftTheme.borderSubtle,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    dt != null
                                        ? DateFormat('MMM dd, yyyy • hh:mm a')
                                            .format(dt)
                                        : dateStr,
                                    style: const TextStyle(
                                      color: Colors.white54,
                                      fontSize: 11,
                                    ),
                                  ),
                                  if (isFastest) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: SwiftTheme.green
                                            .withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: const Text(
                                        'FASTEST',
                                        style: TextStyle(
                                          color: SwiftTheme.green,
                                          fontSize: 9,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  Text(
                                    '${distKm.toStringAsFixed(2)} KM',
                                    style: SwiftTheme.tabular(
                                      const TextStyle(
                                        color: Colors.white,
                                        fontSize: 17,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                    (run['duration'] as String?) ?? '00:00:00',
                                    style: TextStyle(
                                      color: SwiftTheme.accent,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: Icon(
                            Icons.open_in_new,
                            color: SwiftTheme.accent,
                            size: 19,
                          ),
                          tooltip: 'Open Ride Details',
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => RideDetailsPage(rideData: run),
                              ),
                            );
                          },
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.call_split,
                            color: Colors.white54,
                            size: 19,
                          ),
                          tooltip: 'Unbundle back to Logs',
                          onPressed: () async {
                            await RideMergeService.instance
                                .unbundleRunFromStack(_stack, index);
                            widget.onChanged?.call();
                            if (!context.mounted) return;
                            setState(() {
                              _runs.removeAt(index);
                              _highlightedIndex = null;
                            });
                            if (_runs.isEmpty) {
                              Navigator.pop(context);
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
        ),
      ),
    );
  }

  Widget _statCol(String label, String val) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: SwiftTheme.textSubtle,
            fontSize: 9,
            letterSpacing: 1,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          val,
          style: SwiftTheme.tabular(
            const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildOverlayMap(int activeIdx) {
    final basePolylines = <Polyline>[];
    final greyPoints = <LatLng>[];
    List<LatLng> activePoints = const [];

    for (int i = 0; i < _runs.length; i++) {
      final run = _runs[i];
      final pts = RideExportHelper.parseRoutePoints(run['route']);
      greyPoints.addAll(
        RideExportHelper.parseRoutePoints(run['intermediatePoints']),
      );
      if (pts.length < 2) continue;
      if (i == activeIdx) {
        activePoints = pts;
      } else {
        greyPoints.add(pts.first);
        greyPoints.add(pts.last);
        basePolylines.add(
          Polyline(
            points: pts,
            color: SwiftTheme.accent.withValues(alpha: 0.28),
            strokeWidth: 3.0,
          ),
        );
      }
    }

    if (activePoints.length >= 2) {
      basePolylines.add(
        Polyline(
          points: activePoints,
          color: SwiftTheme.green,
          strokeWidth: 5.0,
        ),
      );
    }

    final anchorPts = activePoints.isNotEmpty
        ? activePoints
        : (_runs.isNotEmpty
            ? RideExportHelper.parseRoutePoints(_runs.first['route'])
            : RideExportHelper.parseRoutePoints(_stack['anchorRoute']));
    if (_runs.isEmpty && anchorPts.length >= 2) {
      basePolylines.add(
        Polyline(
          points: anchorPts,
          color: SwiftTheme.accent.withValues(alpha: 0.45),
          strokeWidth: 3.5,
        ),
      );
    }

    return ListenableBuilder(
      listenable: SettingsService.instance,
      builder: (context, _) {
        final style = SettingsService.instance.mapLayerStyle;
        return Stack(
          children: [
            FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter:
                    anchorPts.isNotEmpty ? anchorPts.first : const LatLng(18.52, 73.85),
                initialZoom: 14.0,
              ),
              children: [
                RideMapWidgets.osmTileLayer(style: style),
                PolylineLayer(polylines: basePolylines),
                if (anchorPts.isNotEmpty)
                  MarkerLayer(
                    markers: [
                      ...greyPoints.map(
                        (pt) => Marker(
                          point: pt,
                          width: 20,
                          height: 20,
                          child: RideMapWidgets.intermediatePin(),
                        ),
                      ),
                      Marker(
                        point: anchorPts.first,
                        width: 28,
                        height: 28,
                        child: RideMapWidgets.circleIcon(
                          Colors.green,
                          Icons.play_arrow,
                        ),
                      ),
                      Marker(
                        point: anchorPts.last,
                        width: 28,
                        height: 28,
                        child: RideMapWidgets.circleIcon(
                          Colors.red,
                          Icons.stop,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            Positioned(
              top: 10,
              left: 10,
              child: RideMapWidgets.mapLayerPill(
                currentStyle: style,
                onSelected: (s) =>
                    SettingsService.instance.setMapLayerStyle(s),
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _renameStackDialog() async {
    final controller =
        TextEditingController(text: (_stack['name'] as String?) ?? '');
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: SwiftTheme.surfaceElevated,
        title: const Text(
          'Rename Commute Stack',
          style: TextStyle(color: Colors.white),
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(hintText: 'e.g. Office Commute'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: Colors.white54)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: Text('Save', style: TextStyle(color: SwiftTheme.accent)),
          ),
        ],
      ),
    );

    if (newName != null && newName.isNotEmpty) {
      await RideMergeService.instance.renameStack(_stack, newName);
      widget.onChanged?.call();
      if (mounted) {
        setState(() => _stack['name'] = newName);
      }
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => controller.dispose());
  }

  Future<void> _showAddRidesSheet() async {
    final allUnbundled =
        await RideService.instance.loadAllRides(attachFilePath: true);
    if (!mounted) return;

    if (allUnbundled.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No non-bundled rides available to add.')),
      );
      return;
    }

    // Sort matching routes first, then newest date descending.
    final candidates = List<Map<String, dynamic>>.from(allUnbundled)
      ..sort((a, b) {
        final ma = RideMergeService.instance.ridesMatchStack(a, _stack);
        final mb = RideMergeService.instance.ridesMatchStack(b, _stack);
        if (ma != mb) return ma ? -1 : 1;
        final da = (a['date'] ?? a['startTime'] ?? '').toString();
        final db = (b['date'] ?? b['startTime'] ?? '').toString();
        return db.compareTo(da);
      });

    final selectedIndices = <int>{};
    int previewIndex = 0;
    final previewMapController = MapController();

    final stackAnchorPts = _runs.isNotEmpty
        ? RideExportHelper.parseRoutePoints(_runs.first['route'])
        : RideExportHelper.parseRoutePoints(_stack['anchorRoute']);

    void fitPreview(List<LatLng> candPts) {
      final combined = [...stackAnchorPts, ...candPts];
      if (combined.isEmpty) return;
      if (combined.length == 1) {
        previewMapController.move(combined.first, 14.5);
        return;
      }
      final minLat = combined.map((p) => p.latitude).reduce(min);
      final maxLat = combined.map((p) => p.latitude).reduce(max);
      final minLng = combined.map((p) => p.longitude).reduce(min);
      final maxLng = combined.map((p) => p.longitude).reduce(max);
      if (minLat == maxLat && minLng == maxLng) {
        previewMapController.move(combined.first, 14.5);
        return;
      }
      previewMapController.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds(LatLng(minLat, minLng), LatLng(maxLat, maxLng)),
          padding: const EdgeInsets.all(28),
        ),
      );
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (candidates.isNotEmpty) {
        fitPreview(
          RideExportHelper.parseRoutePoints(candidates[previewIndex]['route']),
        );
      }
    });

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: SwiftTheme.surfaceElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final previewRide = candidates[previewIndex];
          final previewPts =
              RideExportHelper.parseRoutePoints(previewRide['route']);
          final style = SettingsService.instance.mapLayerStyle;

          return SafeArea(
            top: false,
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.78,
              child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 12, 10),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'ADD RIDES TO BUNDLE',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.0,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, color: Colors.white54),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
                // Live route preview map comparing candidate vs bundle
                SizedBox(
                  height: 170,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Stack(
                        children: [
                          FlutterMap(
                            mapController: previewMapController,
                            options: MapOptions(
                              initialCenter: previewPts.isNotEmpty
                                  ? previewPts.first
                                  : (stackAnchorPts.isNotEmpty
                                      ? stackAnchorPts.first
                                      : const LatLng(18.52, 73.85)),
                              initialZoom: 13.5,
                            ),
                            children: [
                              RideMapWidgets.osmTileLayer(style: style),
                              PolylineLayer(
                                polylines: [
                                  if (stackAnchorPts.length >= 2)
                                    Polyline(
                                      points: stackAnchorPts,
                                      color: SwiftTheme.accent
                                          .withValues(alpha: 0.4),
                                      strokeWidth: 3.5,
                                    ),
                                  if (previewPts.length >= 2)
                                    Polyline(
                                      points: previewPts,
                                      color: SwiftTheme.green,
                                      strokeWidth: 4.5,
                                    ),
                                ],
                              ),
                              if (previewPts.isNotEmpty)
                                MarkerLayer(
                                  markers: [
                                    Marker(
                                      point: previewPts.first,
                                      width: 22,
                                      height: 22,
                                      child: RideMapWidgets.circleIcon(
                                        Colors.green,
                                        Icons.play_arrow,
                                      ),
                                    ),
                                    Marker(
                                      point: previewPts.last,
                                      width: 22,
                                      height: 22,
                                      child: RideMapWidgets.circleIcon(
                                        Colors.red,
                                        Icons.stop,
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                          Positioned(
                            left: 8,
                            bottom: 8,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: SwiftTheme.surface.withValues(alpha: 0.9),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                previewPts.length < 2
                                    ? 'No GPS path recorded'
                                    : 'Green = selected preview • Accent = bundle',
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 10,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: candidates.length,
                    itemBuilder: (_, i) {
                      final r = candidates[i];
                      final isMatch = RideMergeService.instance
                          .ridesMatchStack(r, _stack);
                      final isPreview = i == previewIndex;
                      final isChecked = selectedIndices.contains(i);
                      final distKm =
                          (((r['distance'] ?? r['totalDistance']) as num?)
                                      ?.toDouble() ??
                                  0.0) /
                              1000.0;
                      final rawDate =
                          (r['date'] ?? r['startTime'] ?? '').toString();
                      final dt = DateTime.tryParse(rawDate);
                      final rideName = (r['name'] as String?)?.trim() ?? '';

                      return GestureDetector(
                        onTap: () {
                          setSheetState(() => previewIndex = i);
                          fitPreview(
                            RideExportHelper.parseRoutePoints(r['route']),
                          );
                        },
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: SwiftTheme.cardDecoration(
                            color: SwiftTheme.surfaceCard,
                            borderColor: isPreview
                                ? SwiftTheme.accent
                                : SwiftTheme.borderSubtle,
                            radius: 14,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        if (rideName.isNotEmpty) ...[
                                          Flexible(
                                            child: Text(
                                              rideName.toUpperCase(),
                                              style: TextStyle(
                                                color: SwiftTheme.accent,
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold,
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                        ],
                                        if (isMatch)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: SwiftTheme.green
                                                  .withValues(alpha: 0.16),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: const Text(
                                              'MATCH',
                                              style: TextStyle(
                                                color: SwiftTheme.green,
                                                fontSize: 9,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    Text(
                                      dt != null
                                          ? DateFormat('MMM dd • hh:mm a')
                                              .format(dt)
                                          : rawDate,
                                      style: const TextStyle(
                                        color: Colors.white54,
                                        fontSize: 11,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      '${distKm.toStringAsFixed(2)} KM • ${(r['duration'] as String?) ?? '00:00:00'}',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Checkbox(
                                value: isChecked,
                                activeColor: SwiftTheme.accent,
                                onChanged: (val) => setSheetState(() {
                                  if (val == true) {
                                    selectedIndices.add(i);
                                  } else {
                                    selectedIndices.remove(i);
                                  }
                                }),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: selectedIndices.isNotEmpty
                          ? SwiftTheme.accent
                          : SwiftTheme.surfaceCard,
                      foregroundColor: selectedIndices.isNotEmpty
                          ? Colors.black
                          : Colors.white38,
                      minimumSize: const Size(double.infinity, 48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: selectedIndices.isEmpty
                        ? null
                        : () async {
                            final chosen = selectedIndices
                                .map((idx) => candidates[idx])
                                .toList();
                            final updatedRuns = await RideMergeService.instance
                                .appendRidesToStack(_stack, chosen);
                            widget.onChanged?.call();
                            if (!ctx.mounted) return;
                            Navigator.pop(ctx);
                            if (!mounted) return;
                            setState(() {
                              _runs = updatedRuns;
                              _highlightedIndex = null;
                            });
                            _fitAllBounds();
                          },
                    child: Text(
                      selectedIndices.isEmpty
                          ? 'SELECT RIDES TO ADD'
                          : 'ADD (${selectedIndices.length})',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
            ),
            ),
          );
        },
      ),
    );
    previewMapController.dispose();
  }
}
