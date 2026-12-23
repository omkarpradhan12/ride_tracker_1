import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';

import '../services/ride_merge_service.dart';
import '../services/settings_service.dart';
import '../theme/app_theme.dart';
import '../utils/gpx_exporter.dart';
import 'ride_map_widgets.dart';

enum MergeStudioMode { combine, stack }

class MergeStudioResult {
  final MergeStudioMode mode;
  final String name;
  final List<Map<String, dynamic>> rides;
  final Map<String, dynamic>? targetStack;

  const MergeStudioResult({
    required this.mode,
    required this.name,
    required this.rides,
    this.targetStack,
  });
}

class CombinePreviewSheet extends StatefulWidget {
  final List<Map<String, dynamic>> allCandidateRides;
  final Set<String> initialSelectedPathsOrDates;
  final List<Map<String, dynamic>> existingStacks;
  final MergeStudioMode initialMode;
  final Map<String, dynamic>? initialTargetStack;

  const CombinePreviewSheet({
    super.key,
    required this.allCandidateRides,
    required this.initialSelectedPathsOrDates,
    this.existingStacks = const [],
    this.initialMode = MergeStudioMode.combine,
    this.initialTargetStack,
  });

  @override
  State<CombinePreviewSheet> createState() => _CombinePreviewSheetState();
}

class _CombinePreviewSheetState extends State<CombinePreviewSheet> {
  final MapController _mapController = MapController();
  late final TextEditingController _nameController;
  late List<Map<String, dynamic>> _orderedCandidates;
  late Set<int> _checkedIndices;
  late MergeStudioMode _mode;
  Map<String, dynamic>? _targetStack;

  static String _keyFor(Map<String, dynamic> r) =>
      (r['filePath'] ?? r['date'] ?? r['startTime'] ?? '').toString();

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _targetStack = widget.initialTargetStack;
    _nameController = TextEditingController(
      text: _mode == MergeStudioMode.combine ? 'Combined Trip' : 'Office Commute',
    );

    final preSelected = <Map<String, dynamic>>[];
    final remaining = <Map<String, dynamic>>[];
    for (final r in widget.allCandidateRides) {
      if (widget.initialSelectedPathsOrDates.contains(_keyFor(r))) {
        preSelected.add(r);
      } else {
        remaining.add(r);
      }
    }
    _orderedCandidates = [...preSelected, ...remaining];
    _checkedIndices = {for (int i = 0; i < preSelected.length; i++) i};

    WidgetsBinding.instance.addPostFrameCallback((_) => _fitPreviewBounds());
  }

  @override
  void dispose() {
    _mapController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get _selectedRides => [
        for (int i = 0; i < _orderedCandidates.length; i++)
          if (_checkedIndices.contains(i)) _orderedCandidates[i],
      ];

  List<LatLng> _targetStackAnchorPts() {
    final stack = _targetStack;
    if (stack == null) return const [];
    final runs = (stack['runs'] as List?)?.whereType<Map>().toList() ?? [];
    if (runs.isEmpty) {
      return RideExportHelper.parseRoutePoints(stack['anchorRoute']);
    }
    return RideExportHelper.parseRoutePoints(runs.first['route']);
  }

  void _fitPreviewBounds() {
    final selected = _selectedRides;
    final pts = <LatLng>[];
    if (_mode == MergeStudioMode.combine) {
      pts.addAll(RideMergeService.instance.buildCombinePreview(selected).allPoints);
    } else {
      pts.addAll(_targetStackAnchorPts());
      for (final r in selected) {
        pts.addAll(RideExportHelper.parseRoutePoints(r['route']));
      }
    }

    if (pts.isEmpty) return;
    if (pts.length == 1) {
      _mapController.move(pts.first, 14.5);
      return;
    }

    final minLat = pts.map((p) => p.latitude).reduce(min);
    final maxLat = pts.map((p) => p.latitude).reduce(max);
    final minLng = pts.map((p) => p.longitude).reduce(min);
    final maxLng = pts.map((p) => p.longitude).reduce(max);
    if (minLat == maxLat && minLng == maxLng) {
      _mapController.move(pts.first, 14.5);
      return;
    }

    _mapController.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds(LatLng(minLat, minLng), LatLng(maxLat, maxLng)),
        padding: const EdgeInsets.all(28),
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

  void _switchMode(MergeStudioMode next) {
    if (_mode == next) return;
    final currentText = _nameController.text.trim();
    if (next == MergeStudioMode.stack &&
        (currentText.isEmpty || currentText == 'Combined Trip')) {
      _nameController.text = 'Office Commute';
    } else if (next == MergeStudioMode.combine &&
        (currentText.isEmpty || currentText == 'Office Commute')) {
      _nameController.text = 'Combined Trip';
    }
    setState(() => _mode = next);
    _fitPreviewBounds();
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selectedRides;
    final mapStyle = SettingsService.instance.mapLayerStyle;
    final isCombine = _mode == MergeStudioMode.combine;

    final combinePreview =
        isCombine ? RideMergeService.instance.buildCombinePreview(selected) : null;

    final legColors = [
      SwiftTheme.accent,
      SwiftTheme.green,
      Colors.cyanAccent,
      Colors.purpleAccent,
    ];

    final polylines = <Polyline>[];
    final markers = <Marker>[];

    if (isCombine && combinePreview != null) {
      for (int i = 0; i < combinePreview.legRoutes.length; i++) {
        final leg = combinePreview.legRoutes[i];
        if (leg.length >= 2) {
          polylines.add(
            Polyline(
              points: leg,
              color: legColors[i % legColors.length],
              strokeWidth: 4.5,
            ),
          );
        }
      }
      final allPts = combinePreview.allPoints;
      if (allPts.isNotEmpty) {
        markers.addAll(
          combinePreview.intermediatePoints.map(
            (pt) => Marker(
              point: pt,
              width: 20,
              height: 20,
              child: RideMapWidgets.intermediatePin(),
            ),
          ),
        );
        markers.addAll([
          Marker(
            point: allPts.first,
            width: 24,
            height: 24,
            child: RideMapWidgets.circleIcon(Colors.green, Icons.play_arrow),
          ),
          Marker(
            point: allPts.last,
            width: 24,
            height: 24,
            child: RideMapWidgets.circleIcon(Colors.red, Icons.stop),
          ),
        ]);
      }
    } else {
      final anchorPts = _targetStackAnchorPts();
      if (anchorPts.length >= 2) {
        polylines.add(
          Polyline(
            points: anchorPts,
            color: SwiftTheme.accent.withValues(alpha: 0.35),
            strokeWidth: 3.5,
          ),
        );
      }
      final greyPts = <LatLng>[];
      List<LatLng> topRunPts = const [];
      for (int i = 0; i < selected.length; i++) {
        final pts = RideExportHelper.parseRoutePoints(selected[i]['route']);
        if (pts.length < 2) continue;
        if (i == 0) {
          topRunPts = pts;
        } else {
          greyPts.add(pts.first);
          greyPts.add(pts.last);
          polylines.add(
            Polyline(
              points: pts,
              color: SwiftTheme.accent.withValues(alpha: 0.45),
              strokeWidth: 3.2,
            ),
          );
        }
      }
      if (topRunPts.length >= 2) {
        polylines.add(
          Polyline(
            points: topRunPts,
            color: SwiftTheme.green,
            strokeWidth: 4.5,
          ),
        );
      }
      for (final gp in greyPts) {
        markers.add(
          Marker(
            point: gp,
            width: 18,
            height: 18,
            child: RideMapWidgets.intermediatePin(),
          ),
        );
      }
      final pinPts = topRunPts.isNotEmpty ? topRunPts : anchorPts;
      if (pinPts.isNotEmpty) {
        markers.addAll([
          Marker(
            point: pinPts.first,
            width: 24,
            height: 24,
            child: RideMapWidgets.circleIcon(Colors.green, Icons.play_arrow),
          ),
          Marker(
            point: pinPts.last,
            width: 24,
            height: 24,
            child: RideMapWidgets.circleIcon(Colors.red, Icons.stop),
          ),
        ]);
      }
    }

    final stackAvgDistKm = selected.isEmpty
        ? 0.0
        : (selected.fold<double>(
                  0.0,
                  (s, r) =>
                      s +
                      (((r['distance'] ?? r['totalDistance']) as num?)
                              ?.toDouble() ??
                          0.0),
                ) /
                selected.length) /
            1000.0;
    final stackAvgSecs = selected.isEmpty
        ? 0
        : selected.fold<int>(
                0, (s, r) => s + _parseDurationSeconds(r['duration'] as String?)) ~/
            selected.length;

    final canConfirm = isCombine
        ? selected.length >= 2
        : (_targetStack != null ? selected.isNotEmpty : selected.length >= 2);
    final showNameInput = isCombine || _targetStack == null;

    final mapHeight = MediaQuery.of(context).size.height < 680 ? 132.0 : 175.0;
    final initialCenter = markers.isNotEmpty
        ? markers.last.point
        : (polylines.isNotEmpty && polylines.first.points.isNotEmpty
            ? polylines.first.points.first
            : const LatLng(18.52, 73.85));

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.87,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 12, 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'MERGE STUDIO',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.1,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white54),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            // Mode Switcher: Combine (Stitch) vs Stack (Bundle)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: _modePill(
                      label: 'COMBINE (STITCH)',
                      icon: Icons.merge_type,
                      selected: isCombine,
                      onTap: () => _switchMode(MergeStudioMode.combine),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _modePill(
                      label: 'STACK (BUNDLE)',
                      icon: Icons.layers,
                      selected: !isCombine,
                      onTap: () => _switchMode(MergeStudioMode.stack),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: mapHeight,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: FlutterMap(
                    mapController: _mapController,
                    options: MapOptions(
                      initialCenter: initialCenter,
                      initialZoom: 13.5,
                    ),
                    children: [
                      RideMapWidgets.osmTileLayer(style: mapStyle),
                      PolylineLayer(polylines: polylines),
                      if (markers.isNotEmpty) MarkerLayer(markers: markers),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: SwiftTheme.cardDecoration(
                color: SwiftTheme.surfaceCard,
                borderColor: SwiftTheme.borderAccent,
                radius: 12,
              ),
              child: isCombine && combinePreview != null
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _stat('LEGS', '${selected.length}'),
                        _stat(
                          'TOTAL',
                          '${(combinePreview.totalDistanceMeters / 1000).toStringAsFixed(2)} km',
                        ),
                        _stat('TIME', combinePreview.formattedDuration),
                        _stat(
                          'PEAK',
                          '${combinePreview.topSpeedKmH.toStringAsFixed(0)} km/h',
                        ),
                      ],
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _stat(
                          'RUNS',
                          '${selected.length + ((_targetStack?['runs'] as List?)?.length ?? 0)}',
                        ),
                        _stat(
                          'AVG DIST',
                          '${stackAvgDistKm.toStringAsFixed(2)} km',
                        ),
                        _stat(
                          'AVG TIME',
                          '${stackAvgSecs ~/ 60}m ${stackAvgSecs % 60}s',
                        ),
                        _stat(
                          'TARGET',
                          _targetStack == null
                              ? 'New'
                              : ((_targetStack!['name'] as String?) ?? 'Stack'),
                        ),
                      ],
                    ),
            ),
            if (!isCombine && widget.existingStacks.isNotEmpty) ...[
              const SizedBox(height: 8),
              SizedBox(
                height: 34,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: const Text('+ New Bundle'),
                        selected: _targetStack == null,
                        selectedColor: SwiftTheme.accent,
                        backgroundColor: SwiftTheme.surfaceCard,
                        labelStyle: TextStyle(
                          color:
                              _targetStack == null ? Colors.black : Colors.white70,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                        onSelected: (_) {
                          setState(() => _targetStack = null);
                          _fitPreviewBounds();
                        },
                      ),
                    ),
                    ...widget.existingStacks.map((stack) {
                      final selectedTarget = _targetStack == stack;
                      final sName = (stack['name'] as String?) ?? 'Commute';
                      final count =
                          ((stack['runs'] as List?)?.length ?? 0);
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text('$sName ($count)'),
                          selected: selectedTarget,
                          selectedColor: SwiftTheme.accent,
                          backgroundColor: SwiftTheme.surfaceCard,
                          labelStyle: TextStyle(
                            color: selectedTarget ? Colors.black : Colors.white70,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                          onSelected: (_) {
                            setState(() => _targetStack = stack);
                            _fitPreviewBounds();
                          },
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ],
            if (showNameInput) ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: _nameController,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: isCombine ? 'Combined Trip Name' : 'New Bundle Name',
                    labelStyle:
                        const TextStyle(color: Colors.white54, fontSize: 12),
                    filled: true,
                    fillColor: SwiftTheme.surfaceCard,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: _orderedCandidates.length,
                itemBuilder: (_, i) {
                  final r = _orderedCandidates[i];
                  final checked = _checkedIndices.contains(i);
                  final distKm =
                      (((r['distance'] ?? r['totalDistance']) as num?)
                                  ?.toDouble() ??
                              0.0) /
                          1000.0;
                  final rawDate =
                      (r['date'] ?? r['startTime'] ?? '').toString();
                  final dt = DateTime.tryParse(rawDate);
                  final name = (r['name'] as String?)?.trim() ?? '';
                  final isStackMatch = !isCombine &&
                      _targetStack != null &&
                      RideMergeService.instance.ridesMatchStack(r, _targetStack!);

                  return GestureDetector(
                    onTap: () {
                      setState(() {
                        if (checked) {
                          _checkedIndices.remove(i);
                        } else {
                          _checkedIndices.add(i);
                        }
                      });
                      _fitPreviewBounds();
                    },
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 7),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: SwiftTheme.cardDecoration(
                        color: SwiftTheme.surfaceCard,
                        borderColor: checked
                            ? SwiftTheme.accent
                            : SwiftTheme.borderSubtle,
                        radius: 12,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    if (name.isNotEmpty) ...[
                                      Flexible(
                                        child: Text(
                                          name.toUpperCase(),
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
                                    if (isStackMatch)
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
                                      ? DateFormat('MMM dd • hh:mm a').format(dt)
                                      : rawDate,
                                  style: const TextStyle(
                                    color: Colors.white54,
                                    fontSize: 11,
                                  ),
                                ),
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
                            value: checked,
                            activeColor: SwiftTheme.accent,
                            onChanged: (val) {
                              setState(() {
                                if (val == true) {
                                  _checkedIndices.add(i);
                                } else {
                                  _checkedIndices.remove(i);
                                }
                              });
                              _fitPreviewBounds();
                            },
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor:
                        canConfirm ? SwiftTheme.accent : SwiftTheme.surfaceCard,
                    foregroundColor: canConfirm ? Colors.black : Colors.white38,
                    minimumSize: const Size(double.infinity, 48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: canConfirm
                      ? () {
                          final rawName = _nameController.text.trim();
                          final fallback =
                              isCombine ? 'Combined Trip' : 'Office Commute';
                          Navigator.pop(
                            context,
                            MergeStudioResult(
                              mode: _mode,
                              name: rawName.isEmpty ? fallback : rawName,
                              rides: selected,
                              targetStack:
                                  isCombine ? null : _targetStack,
                            ),
                          );
                        }
                      : null,
                  child: Text(
                    _confirmLabel(
                      isCombine: isCombine,
                      canConfirm: canConfirm,
                      count: selected.length,
                    ),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _confirmLabel({
    required bool isCombine,
    required bool canConfirm,
    required int count,
  }) {
    if (!canConfirm) {
      return isCombine || _targetStack == null
          ? 'SELECT AT LEAST 2 RIDES'
          : 'SELECT AT LEAST 1 RIDE';
    }
    if (isCombine) return 'COMBINE ($count LEGS)';
    if (_targetStack != null) {
      final sName = (_targetStack!['name'] as String?) ?? 'BUNDLE';
      return 'ADD TO ${sName.toUpperCase()} ($count)';
    }
    return 'CREATE BUNDLE ($count RUNS)';
  }

  Widget _modePill({
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? SwiftTheme.accent.withValues(alpha: 0.2)
              : SwiftTheme.surfaceCard,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? SwiftTheme.accent : SwiftTheme.borderSubtle,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 14,
              color: selected ? SwiftTheme.accent : Colors.white54,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: selected ? SwiftTheme.accent : Colors.white70,
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stat(String label, String value) {
    return Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: SwiftTheme.textSubtle,
              fontSize: 9,
              letterSpacing: 0.9,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: SwiftTheme.tabular(
              const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
