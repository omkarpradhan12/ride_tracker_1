import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';

import '../models/ride_photo.dart';
import '../services/fuel_service.dart';
import '../services/settings_service.dart';
import '../theme/app_theme.dart';
import '../utils/gpx_exporter.dart';
import '../widgets/elevation_widgets.dart';
import '../widgets/ride_map_widgets.dart';

enum _DetailColorMode { speed, elevation3d }

enum _DetailViewMode { map, orbit3d }

class RideDetailsPage extends StatefulWidget {
  final Map<String, dynamic> rideData;
  final VoidCallback? onRideUpdated;
  const RideDetailsPage({
    super.key,
    required this.rideData,
    this.onRideUpdated,
  });

  @override
  State<RideDetailsPage> createState() => _RideDetailsPageState();
}

class _RideDetailsPageState extends State<RideDetailsPage> {
  late Map<String, dynamic> _ride;
  late List<LatLng> route;
  late List<LatLng> _intermediatePoints;
  late List<double> segmentSpeeds;
  late List<double> elevations;
  late List<RidePhoto> photos;
  final MapController _mapController = MapController();

  RidePhoto? _selectedPhoto;
  _DetailColorMode _colorMode = _DetailColorMode.speed;
  _DetailViewMode _viewMode = _DetailViewMode.map;
  int? _inspectedIndex;

  @override
  void initState() {
    super.initState();
    _ride = Map<String, dynamic>.from(widget.rideData);

    route = RideExportHelper.parseRoutePoints(_ride['route']);
    _intermediatePoints =
        RideExportHelper.parseRoutePoints(_ride['intermediatePoints']);

    segmentSpeeds = [];
    if (_ride['segmentSpeeds'] != null) {
      segmentSpeeds = List<double>.from(
        (_ride['segmentSpeeds'] as List).map((e) => (e as num).toDouble()),
      );
    }

    elevations = [];
    if (_ride['elevations'] != null) {
      elevations = List<double>.from(
        (_ride['elevations'] as List).map((e) => (e as num).toDouble()),
      );
    }

    photos = [];
    if (_ride['photos'] != null) {
      for (final p in _ride['photos'] as List) {
        try {
          photos.add(RidePhoto.fromJson(Map<String, dynamic>.from(p)));
        } catch (_) {}
      }
    }

    if (route.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _fitBounds());
    }
  }

  void _fitBounds() {
    if (route.isEmpty) return;

    if (route.length == 1) {
      _mapController.move(route.first, 16.0);
      return;
    }

    final minLat = route.map((p) => p.latitude).reduce(min);
    final maxLat = route.map((p) => p.latitude).reduce(max);
    final minLng = route.map((p) => p.longitude).reduce(min);
    final maxLng = route.map((p) => p.longitude).reduce(max);

    if (minLat == maxLat && minLng == maxLng) {
      _mapController.move(route.first, 16.0);
      return;
    }

    _mapController.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds(LatLng(minLat, minLng), LatLng(maxLat, maxLng)),
        padding: const EdgeInsets.all(50),
      ),
    );
  }

  double _computeAvgSpeedKmH(double distMeters, String durationStr) {
    final stored = (_ride['avgSpeed'] as num?)?.toDouble();
    if (stored != null && stored > 0) return stored;
    final parts = durationStr.split(':');
    if (parts.length != 3) return 0.0;
    final seconds = (int.tryParse(parts[0]) ?? 0) * 3600 +
        (int.tryParse(parts[1]) ?? 0) * 60 +
        (int.tryParse(parts[2]) ?? 0);
    if (seconds <= 0) return 0.0;
    return (distMeters / 1000.0) / (seconds / 3600.0);
  }

  Future<void> _showEditRideDialog() async {
    final nameCtrl =
        TextEditingController(text: (_ride['name'] as String?) ?? '');
    final distKm =
        (((_ride['distance'] ?? _ride['totalDistance']) as num?)?.toDouble() ??
                0.0) /
            1000.0;
    final distCtrl = TextEditingController(text: distKm.toStringAsFixed(2));
    final notesCtrl =
        TextEditingController(text: (_ride['notes'] as String?) ?? '');

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: SwiftTheme.surfaceElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            18,
            20,
            MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'EDIT RIDE DETAILS',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: nameCtrl,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'Ride Name',
                    labelStyle: TextStyle(color: Colors.white54),
                    hintText: 'e.g. Morning Loop',
                    hintStyle: TextStyle(color: Colors.white24),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: distCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    labelText: 'Distance (km)',
                    labelStyle: const TextStyle(color: Colors.white54),
                    suffixText: 'KM',
                    suffixStyle: TextStyle(color: SwiftTheme.accent),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: notesCtrl,
                  maxLines: 3,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'Notes',
                    labelStyle: TextStyle(color: Colors.white54),
                    hintText: 'Road conditions, weather, bike feel...',
                    hintStyle: TextStyle(color: Colors.white24),
                  ),
                ),
                const SizedBox(height: 18),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: SwiftTheme.accent,
                    minimumSize: const Size(double.infinity, 48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text(
                    'SAVE CHANGES',
                    style: TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (saved == true) {
      final newDistKm = double.tryParse(distCtrl.text.trim());
      final oldSnapshot = Map<String, dynamic>.from(_ride);

      setState(() {
        final newName = nameCtrl.text.trim();
        if (newName.isNotEmpty) {
          _ride['name'] = newName;
        } else {
          _ride.remove('name');
        }
        final newNotes = notesCtrl.text.trim();
        if (newNotes.isNotEmpty) {
          _ride['notes'] = newNotes;
        } else {
          _ride.remove('notes');
        }
        if (newDistKm != null && newDistKm >= 0) {
          _ride['distance'] = newDistKm * 1000.0;
          final parts = ((_ride['duration'] as String?) ?? '00:00:00').split(':');
          if (parts.length == 3) {
            final secs = (int.tryParse(parts[0]) ?? 0) * 3600 +
                (int.tryParse(parts[1]) ?? 0) * 60 +
                (int.tryParse(parts[2]) ?? 0);
            if (secs > 0) {
              _ride['avgSpeed'] = double.parse(
                (newDistKm / (secs / 3600.0)).toStringAsFixed(1),
              );
            }
          }
        }
      });

      final filePath = _ride['filePath'] as String?;
      if (filePath != null) {
        final file = File(filePath);
        if (await file.exists()) {
          final toWrite = Map<String, dynamic>.from(_ride)..remove('filePath');
          await file.writeAsString(jsonEncode(toWrite));
        }
      }

      if (newDistKm != null && newDistKm >= 0) {
        await FuelService.instance.removeRideFromMileageIndex(oldSnapshot);
        await FuelService.instance.recordRideDistance(_ride);
      }
      widget.onRideUpdated?.call();
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      nameCtrl.dispose();
      distCtrl.dispose();
      notesCtrl.dispose();
    });
  }

  @override
  Widget build(BuildContext context) {
    final dateStr =
        (_ride['date'] ?? _ride['startTime']) as String? ??
            DateTime.now().toIso8601String();
    final canEdit = _ride['filePath'] != null;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          ((_ride['name'] as String?)?.isNotEmpty == true
                  ? _ride['name'] as String
                  : "RIDE DETAILS")
              .toUpperCase(),
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
        ),
        backgroundColor: SwiftTheme.surface,
        foregroundColor: Colors.white,
        actions: [
          if (canEdit)
            IconButton(
              icon: Icon(Icons.edit_note, color: SwiftTheme.accent),
              tooltip: 'Edit Distance & Notes',
              onPressed: _showEditRideDialog,
            ),
          PopupMenuButton<String>(
            icon: Icon(Icons.share, color: SwiftTheme.accent),
            color: SwiftTheme.surfaceElevated,
            onSelected: (v) {
              if (v == 'file') RideExportHelper.shareRideJson(_ride);
              if (v == 'gpx') RideExportHelper.shareRideGpx(route, dateStr);
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'file',
                child: Row(
                  children: [
                    Icon(
                      Icons.file_upload_outlined,
                      color: SwiftTheme.accent,
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    const Text(
                      "Export Ride File",
                      style: TextStyle(color: Colors.white),
                    ),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'gpx',
                child: Row(
                  children: [
                    Icon(
                      Icons.map_outlined,
                      color: SwiftTheme.accent,
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    const Text(
                      "Export GPX Route",
                      style: TextStyle(color: Colors.white),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      backgroundColor: SwiftTheme.bgBase,
      body: SafeArea(
        top: false,
        child: Column(
          children: [
          _buildDetailHeader(),
          _buildModeControls(),
          Expanded(
            child: _viewMode == _DetailViewMode.orbit3d
                ? Route3DOrbitView(route: route, elevations: elevations)
                : _buildMap(),
          ),
          if (_colorMode == _DetailColorMode.speed &&
              _viewMode == _DetailViewMode.map)
            SpeedZoneBreakdownBar(segmentSpeeds: segmentSpeeds),
          if (elevations.length >= 2)
            ElevationProfileChart(
              elevations: elevations,
              segmentSpeeds: segmentSpeeds,
              selectedIndex: _inspectedIndex,
              onIndexSelected: (idx) {
                setState(() => _inspectedIndex = idx);
                if (idx != null &&
                    idx >= 0 &&
                    idx < route.length &&
                    _viewMode == _DetailViewMode.map) {
                  _mapController.move(route[idx], _mapController.camera.zoom);
                }
              },
            ),
          if (photos.isNotEmpty) _buildPhotoStrip(),
          if (_selectedPhoto != null) _buildPhotoOverlay(_selectedPhoto!),
          ],
        ),
      ),
    );
  }

  Widget _buildModeControls() {
    final hasElev = elevations.length >= 2;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: const BoxDecoration(
        color: SwiftTheme.surfaceCard,
        border: Border(bottom: BorderSide(color: SwiftTheme.borderSubtle)),
      ),
      child: Row(
        children: [
          _modeChip(
            label: 'SPEED',
            icon: Icons.speed,
            selected: _colorMode == _DetailColorMode.speed &&
                _viewMode == _DetailViewMode.map,
            onTap: () => setState(() {
              _viewMode = _DetailViewMode.map;
              _colorMode = _DetailColorMode.speed;
            }),
          ),
          const SizedBox(width: 8),
          _modeChip(
            label: '3D ELEV',
            icon: Icons.terrain,
            selected: _colorMode == _DetailColorMode.elevation3d &&
                _viewMode == _DetailViewMode.map,
            onTap: () => setState(() {
              _viewMode = _DetailViewMode.map;
              _colorMode = _DetailColorMode.elevation3d;
            }),
          ),
          const SizedBox(width: 8),
          _modeChip(
            label: hasElev ? '3D ORBIT' : 'ORBIT',
            icon: Icons.view_in_ar,
            selected: _viewMode == _DetailViewMode.orbit3d,
            onTap: () => setState(() => _viewMode = _DetailViewMode.orbit3d),
          ),
        ],
      ),
    );
  }

  Widget _modeChip({
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: BoxDecoration(
            color: selected
                ? SwiftTheme.accent.withValues(alpha: 0.18)
                : SwiftTheme.surface,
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
              const SizedBox(width: 5),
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
      ),
    );
  }

  Widget _buildMap() {
    if (route.isEmpty) {
      return const Center(
        child: Text(
          "No path recorded",
          style: TextStyle(color: Colors.white24),
        ),
      );
    }

    int? peakIdx;
    if (_colorMode == _DetailColorMode.elevation3d &&
        elevations.length >= 2) {
      double maxAlt = -double.infinity;
      final limit = min(route.length, elevations.length);
      for (int i = 0; i < limit; i++) {
        if (elevations[i] > maxAlt) {
          maxAlt = elevations[i];
          peakIdx = i;
        }
      }
    }

    return ListenableBuilder(
      listenable: SettingsService.instance,
      builder: (context, _) {
        final mapStyle = SettingsService.instance.mapLayerStyle;
        return Stack(
          children: [
            FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: route.first,
                initialZoom: 15.0,
              ),
              children: [
                RideMapWidgets.osmTileLayer(style: mapStyle),
                PolylineLayer(
                  polylines: _colorMode == _DetailColorMode.elevation3d
                      ? RideMapWidgets.build3dElevationPolylines(
                          route,
                          elevations,
                        )
                      : RideMapWidgets.buildHeatmapPolylines(
                          route,
                          segmentSpeeds,
                          fallbackSolidIfNoSpeeds: true,
                        ),
                ),
                MarkerLayer(
                  markers: [
                    ..._intermediatePoints.map(
                      (pt) => Marker(
                        point: pt,
                        width: 22,
                        height: 22,
                        child: RideMapWidgets.intermediatePin(),
                      ),
                    ),
                    Marker(
                      point: route.first,
                      width: 30,
                      height: 30,
                      child: RideMapWidgets.circleIcon(
                        Colors.green,
                        Icons.play_arrow,
                      ),
                    ),
                    Marker(
                      point: route.last,
                      width: 30,
                      height: 30,
                      child: RideMapWidgets.circleIcon(Colors.red, Icons.stop),
                    ),
                    if (peakIdx != null)
                      Marker(
                        point: route[peakIdx],
                        width: 68,
                        height: 28,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: SwiftTheme.surface.withValues(alpha: 0.92),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.redAccent),
                          ),
                          child: Center(
                            child: Text(
                              '▲ ${elevations[peakIdx].toStringAsFixed(0)}m',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (_inspectedIndex != null &&
                        _inspectedIndex! >= 0 &&
                        _inspectedIndex! < route.length)
                      Marker(
                        point: route[_inspectedIndex!],
                        width: 22,
                        height: 22,
                        child: Container(
                          decoration: BoxDecoration(
                            color: SwiftTheme.accent,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2.5),
                          ),
                        ),
                      ),
                    ...photos.map(
                      (p) => Marker(
                        point: LatLng(p.latitude, p.longitude),
                        width: 54,
                        height: 64,
                        child: GestureDetector(
                          onTap: () => setState(() => _selectedPhoto = p),
                          child: RideMapWidgets.photoMarker(p),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            Positioned(
              top: 12,
              left: 12,
              child: RideMapWidgets.mapLayerPill(
                currentStyle: mapStyle,
                onSelected: (s) =>
                    SettingsService.instance.setMapLayerStyle(s),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildPhotoStrip() {
    return Container(
      height: 80,
      color: SwiftTheme.surface,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.all(8),
        itemCount: photos.length,
        itemBuilder: (_, i) {
          final photo = photos[i];
          return GestureDetector(
            onTap: () => setState(() => _selectedPhoto = photo),
            child: Container(
              margin: const EdgeInsets.only(right: 8),
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.deepPurpleAccent, width: 2),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.file(
                  File(photo.filePath),
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const Icon(
                    Icons.broken_image,
                    color: Colors.white24,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildPhotoOverlay(RidePhoto photo) {
    return GestureDetector(
      onTap: () => setState(() => _selectedPhoto = null),
      child: Container(
        color: Colors.black87,
        child: Stack(
          children: [
            Center(
              child: Image.file(
                File(photo.filePath),
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const Icon(
                  Icons.broken_image,
                  color: Colors.white,
                  size: 64,
                ),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white),
                onPressed: () => setState(() => _selectedPhoto = null),
              ),
            ),
            Positioned(
              bottom: 16,
              left: 0,
              right: 0,
              child: Text(
                DateFormat('MMM dd, yyyy • hh:mm a').format(photo.timestamp),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDetailHeader() {
    final distMeters =
        ((_ride['distance'] ?? _ride['totalDistance']) as num?)?.toDouble() ??
            0.0;
    final durationStr = (_ride['duration'] as String?) ?? '00:00:00';
    final topSpeedVal = (_ride['topSpeed'] as num?)?.toDouble() ?? 0.0;
    final avgSpeedVal = _computeAvgSpeedKmH(distMeters, durationStr);
    final elevGain = (_ride['elevationGain'] as num?)?.toDouble();
    final maxElev = (_ride['maxElevation'] as num?)?.toDouble();
    final notes = (_ride['notes'] as String?)?.trim() ?? '';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: const BoxDecoration(
        color: SwiftTheme.surface,
        border: Border(bottom: BorderSide(color: SwiftTheme.borderSubtle)),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _detailTile(
                "DISTANCE",
                (distMeters / 1000).toStringAsFixed(2),
                "KM",
              ),
              _detailTile("TIME", durationStr, ""),
              _detailTile("TOP SPEED", topSpeedVal.toStringAsFixed(1), "KM/H"),
            ],
          ),
          const SizedBox(height: 10),
          Container(height: 0.5, color: SwiftTheme.borderSubtle),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _detailSubTile(
                "AVG SPEED",
                "${avgSpeedVal.toStringAsFixed(1)} KM/H",
              ),
              if (elevGain != null)
                _detailSubTile(
                  "ELEV GAIN",
                  "+${elevGain.toStringAsFixed(0)} m",
                ),
              if (maxElev != null)
                _detailSubTile(
                  "PEAK ALT",
                  "${maxElev.toStringAsFixed(0)} m",
                ),
            ],
          ),
          if (notes.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: SwiftTheme.surfaceCard,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: SwiftTheme.borderSubtle),
              ),
              child: Text(
                notes,
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _detailTile(String label, String val, String unit) => Column(
        children: [
          Text(
            label,
            style: const TextStyle(color: SwiftTheme.textMuted, fontSize: 10),
          ),
          Text(
            val,
            style: SwiftTheme.tabular(
              const TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          if (unit.isNotEmpty)
            Text(
              unit,
              style: TextStyle(color: SwiftTheme.accent, fontSize: 10),
            ),
        ],
      );

  Widget _detailSubTile(String label, String val) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            "$label: ",
            style: const TextStyle(color: SwiftTheme.textSubtle, fontSize: 11),
          ),
          Text(
            val,
            style: SwiftTheme.tabular(
              const TextStyle(
                color: Colors.white70,
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      );
}
