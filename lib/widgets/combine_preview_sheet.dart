import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';

import '../services/ride_merge_service.dart';
import '../services/settings_service.dart';
import '../theme/app_theme.dart';
import 'ride_map_widgets.dart';

class CombinePreviewResult {
  final String name;
  final List<Map<String, dynamic>> rides;

  const CombinePreviewResult({required this.name, required this.rides});
}

class CombinePreviewSheet extends StatefulWidget {
  final List<Map<String, dynamic>> allCandidateRides;
  final Set<String> initialSelectedPathsOrDates;

  const CombinePreviewSheet({
    super.key,
    required this.allCandidateRides,
    required this.initialSelectedPathsOrDates,
  });

  @override
  State<CombinePreviewSheet> createState() => _CombinePreviewSheetState();
}

class _CombinePreviewSheetState extends State<CombinePreviewSheet> {
  final MapController _mapController = MapController();
  final TextEditingController _nameController =
      TextEditingController(text: 'Combined Trip');
  late List<Map<String, dynamic>> _orderedCandidates;
  late Set<int> _checkedIndices;

  static String _keyFor(Map<String, dynamic> r) =>
      (r['filePath'] ?? r['date'] ?? r['startTime'] ?? '').toString();

  @override
  void initState() {
    super.initState();
    // Place pre-selected rides first, preserving newest-first order inside each group.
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

  void _fitPreviewBounds() {
    final preview = RideMergeService.instance.buildCombinePreview(_selectedRides);
    final pts = preview.allPoints;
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

  @override
  Widget build(BuildContext context) {
    final selected = _selectedRides;
    final preview = RideMergeService.instance.buildCombinePreview(selected);
    final allPts = preview.allPoints;
    final mapStyle = SettingsService.instance.mapLayerStyle;
    final canCombine = selected.length >= 2;

    final legColors = [
      SwiftTheme.accent,
      SwiftTheme.green,
      Colors.cyanAccent,
      Colors.purpleAccent,
    ];

    final mapHeight =
        MediaQuery.of(context).size.height < 680 ? 140.0 : 185.0;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.85,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'COMBINE ROUTE PREVIEW',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.0,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white54),
                    onPressed: () => Navigator.pop(context),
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
                      initialCenter: allPts.isNotEmpty
                          ? allPts.first
                          : const LatLng(18.52, 73.85),
                      initialZoom: 13.5,
                    ),
                    children: [
                      RideMapWidgets.osmTileLayer(style: mapStyle),
                      PolylineLayer(
                        polylines: [
                          for (int i = 0; i < preview.legRoutes.length; i++)
                            if (preview.legRoutes[i].length >= 2)
                              Polyline(
                                points: preview.legRoutes[i],
                                color: legColors[i % legColors.length],
                                strokeWidth: 4.5,
                              ),
                        ],
                      ),
                      if (allPts.isNotEmpty)
                        MarkerLayer(
                          markers: [
                            ...preview.intermediatePoints.map(
                              (pt) => Marker(
                                point: pt,
                                width: 20,
                                height: 20,
                                child: RideMapWidgets.intermediatePin(),
                              ),
                            ),
                            Marker(
                              point: allPts.first,
                              width: 24,
                              height: 24,
                              child: RideMapWidgets.circleIcon(
                                Colors.green,
                                Icons.play_arrow,
                              ),
                            ),
                            Marker(
                              point: allPts.last,
                              width: 24,
                              height: 24,
                              child: RideMapWidgets.circleIcon(
                                Colors.red,
                                Icons.stop,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: SwiftTheme.cardDecoration(
                color: SwiftTheme.surfaceCard,
                borderColor: SwiftTheme.borderAccent,
                radius: 12,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _stat('LEGS', '${selected.length}'),
                  _stat(
                    'TOTAL',
                    '${(preview.totalDistanceMeters / 1000).toStringAsFixed(2)} km',
                  ),
                  _stat('TIME', preview.formattedDuration),
                  _stat('PEAK', '${preview.topSpeedKmH.toStringAsFixed(0)} km/h'),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: _nameController,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                decoration: InputDecoration(
                  labelText: 'Combined Trip Name',
                  labelStyle: const TextStyle(color: Colors.white54, fontSize: 12),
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
                                if (name.isNotEmpty)
                                  Text(
                                    name.toUpperCase(),
                                    style: TextStyle(
                                      color: SwiftTheme.accent,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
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
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor:
                      canCombine ? SwiftTheme.accent : SwiftTheme.surfaceCard,
                  foregroundColor: canCombine ? Colors.black : Colors.white38,
                  minimumSize: const Size(double.infinity, 48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: canCombine
                    ? () {
                        final tripName = _nameController.text.trim();
                        Navigator.pop(
                          context,
                          CombinePreviewResult(
                            name:
                                tripName.isEmpty ? 'Combined Trip' : tripName,
                            rides: selected,
                          ),
                        );
                      }
                    : null,
                child: Text(
                  canCombine
                      ? 'COMBINE (${selected.length} LEGS)'
                      : 'SELECT AT LEAST 2 RIDES',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stat(String label, String value) {
    return Column(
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
        ),
      ],
    );
  }
}
