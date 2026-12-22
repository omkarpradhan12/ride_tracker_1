import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' hide Path;

import '../services/settings_service.dart';
import '../theme/app_theme.dart';
import 'ride_map_widgets.dart';

/// Segmented horizontal breakdown showing percentage of segments per speed zone.
class SpeedZoneBreakdownBar extends StatelessWidget {
  final List<double> segmentSpeeds;

  const SpeedZoneBreakdownBar({super.key, required this.segmentSpeeds});

  @override
  Widget build(BuildContext context) {
    if (segmentSpeeds.isEmpty) return const SizedBox.shrink();
    final ranges = SettingsService.instance.ranges;
    if (ranges.isEmpty) return const SizedBox.shrink();

    final counts = List<int>.filled(ranges.length, 0);
    for (final s in segmentSpeeds) {
      int matched = ranges.length - 1;
      for (int i = 0; i < ranges.length; i++) {
        if (s <= ranges[i].threshold) {
          matched = i;
          break;
        }
      }
      counts[matched]++;
    }

    final total = segmentSpeeds.length;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      color: SwiftTheme.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 8,
              child: Row(
                children: [
                  for (int i = 0; i < ranges.length; i++)
                    if (counts[i] > 0)
                      Expanded(
                        flex: counts[i],
                        child: Container(color: ranges[i].color),
                      ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              for (int i = 0; i < ranges.length; i++)
                if (counts[i] > 0)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: ranges[i].color,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${_zoneLabel(ranges, i)} (${((counts[i] / total) * 100).round()}%)',
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
            ],
          ),
        ],
      ),
    );
  }

  String _zoneLabel(List ranges, int i) {
    if (i == 0) return '0–${ranges[i].threshold.toInt()}';
    if (i == ranges.length - 1) return '${ranges[i - 1].threshold.toInt()}+';
    return '${ranges[i - 1].threshold.toInt() + 1}–${ranges[i].threshold.toInt()}';
  }
}

/// Interactive shaded elevation silhouette chart. Scrubbing selects an index
/// along the route so RideDetailsPage can sync a live marker pin on the map.
class ElevationProfileChart extends StatelessWidget {
  final List<double> elevations;
  final List<double> segmentSpeeds;
  final int? selectedIndex;
  final ValueChanged<int?> onIndexSelected;

  const ElevationProfileChart({
    super.key,
    required this.elevations,
    required this.segmentSpeeds,
    required this.selectedIndex,
    required this.onIndexSelected,
  });

  @override
  Widget build(BuildContext context) {
    if (elevations.length < 2) return const SizedBox.shrink();

    final minAlt = elevations.reduce(min);
    final maxAlt = elevations.reduce(max);
    final idx = selectedIndex?.clamp(0, elevations.length - 1);
    final selectedAlt = idx != null ? elevations[idx] : null;
    final selectedSpeed = (idx != null && idx < segmentSpeeds.length)
        ? segmentSpeeds[idx]
        : null;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      decoration: const BoxDecoration(
        color: SwiftTheme.surface,
        border: Border(top: BorderSide(color: SwiftTheme.borderSubtle)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'ELEVATION PROFILE',
                style: TextStyle(
                  color: SwiftTheme.accent,
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.2,
                ),
              ),
              Text(
                selectedAlt != null
                    ? '${selectedAlt.toStringAsFixed(0)} m'
                        '${selectedSpeed != null ? ' • ${selectedSpeed.toStringAsFixed(1)} km/h' : ''}'
                    : '${minAlt.toStringAsFixed(0)}m – ${maxAlt.toStringAsFixed(0)}m (drag to scrub)',
                style: SwiftTheme.tabular(
                  const TextStyle(color: Colors.white70, fontSize: 11),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              void handleDx(double dx) {
                final t = (dx / constraints.maxWidth).clamp(0.0, 1.0);
                final target = (t * (elevations.length - 1)).round();
                onIndexSelected(target);
              }

              return GestureDetector(
                onTapDown: (d) => handleDx(d.localPosition.dx),
                onHorizontalDragUpdate: (d) => handleDx(d.localPosition.dx),
                onDoubleTap: () => onIndexSelected(null),
                child: SizedBox(
                  height: 76,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: _ElevationSilhouettePainter(
                      elevations: elevations,
                      minAlt: minAlt,
                      maxAlt: maxAlt,
                      selectedIndex: idx,
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ElevationSilhouettePainter extends CustomPainter {
  final List<double> elevations;
  final double minAlt;
  final double maxAlt;
  final int? selectedIndex;

  _ElevationSilhouettePainter({
    required this.elevations,
    required this.minAlt,
    required this.maxAlt,
    required this.selectedIndex,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final span = max(maxAlt - minAlt, 5.0);
    final path = Path();
    final linePath = Path();

    final points = <Offset>[];
    for (int i = 0; i < elevations.length; i++) {
      final x = (i / (elevations.length - 1)) * size.width;
      final norm = (elevations[i] - minAlt) / span;
      final y = size.height - 8 - norm * (size.height - 16);
      points.add(Offset(x, y));
    }

    path.moveTo(0, size.height);
    for (int i = 0; i < points.length; i++) {
      path.lineTo(points[i].dx, points[i].dy);
      if (i == 0) {
        linePath.moveTo(points[i].dx, points[i].dy);
      } else {
        linePath.lineTo(points[i].dx, points[i].dy);
      }
    }
    path.lineTo(size.width, size.height);
    path.close();

    final fillPaint = Paint()
      ..shader = ui.Gradient.linear(
        const Offset(0, 0),
        Offset(0, size.height),
        [
          const Color(0xFFFF7043).withValues(alpha: 0.45),
          const Color(0xFF26C6DA).withValues(alpha: 0.06),
        ],
      );
    canvas.drawPath(path, fillPaint);

    final strokePaint = Paint()
      ..shader = ui.Gradient.linear(
        const Offset(0, 0),
        Offset(0, size.height),
        [const Color(0xFFFF5252), const Color(0xFF26C6DA)],
      )
      ..strokeWidth = 2.2
      ..style = PaintingStyle.stroke;
    canvas.drawPath(linePath, strokePaint);

    if (selectedIndex != null &&
        selectedIndex! >= 0 &&
        selectedIndex! < points.length) {
      final pt = points[selectedIndex!];
      final guidePaint = Paint()
        ..color = Colors.white38
        ..strokeWidth = 1.0;
      canvas.drawLine(Offset(pt.dx, 0), Offset(pt.dx, size.height), guidePaint);
      canvas.drawCircle(
        pt,
        5.0,
        Paint()..color = SwiftTheme.accent,
      );
      canvas.drawCircle(
        pt,
        5.0,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(_ElevationSilhouettePainter oldDelegate) {
    return oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.elevations.length != elevations.length;
  }
}

/// Pure-Flutter 3D perspective orbit viewer for a ride's route + elevation.
/// Works 100% offline with drag-to-orbit rotation & tilt.
class Route3DOrbitView extends StatefulWidget {
  final List<LatLng> route;
  final List<double> elevations;

  const Route3DOrbitView({
    super.key,
    required this.route,
    required this.elevations,
  });

  @override
  State<Route3DOrbitView> createState() => _Route3DOrbitViewState();
}

class _Route3DOrbitViewState extends State<Route3DOrbitView> {
  double _yaw = 0.65;
  double _pitch = 0.52;

  @override
  Widget build(BuildContext context) {
    if (widget.route.length < 2) {
      return const Center(
        child: Text(
          'Need at least 2 points for 3D route view.',
          style: TextStyle(color: Colors.white38),
        ),
      );
    }

    final hasElevation = widget.elevations.length >= 2;

    return GestureDetector(
      onPanUpdate: (details) {
        setState(() {
          _yaw += details.delta.dx * 0.01;
          _pitch = (_pitch + details.delta.dy * 0.008).clamp(0.18, 1.35);
        });
      },
      child: Stack(
        children: [
          Container(
            decoration: const BoxDecoration(
              gradient: RadialGradient(
                center: Alignment.center,
                radius: 1.1,
                colors: [Color(0xFF141822), SwiftTheme.bgBase],
              ),
            ),
            child: CustomPaint(
              painter: _Route3DOrbitPainter(
                route: widget.route,
                elevations: widget.elevations,
                yaw: _yaw,
                pitch: _pitch,
              ),
              size: Size.infinite,
            ),
          ),
          Positioned(
            top: 12,
            left: 14,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: SwiftTheme.surface.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: SwiftTheme.borderSubtle),
              ),
              child: Text(
                hasElevation
                    ? 'Drag to orbit & tilt 3D terrain ribbon'
                    : 'Flat 3D orbit (no elevation logged on this ride)',
                style: const TextStyle(color: Colors.white60, fontSize: 11),
              ),
            ),
          ),
          Positioned(
            top: 10,
            right: 12,
            child: IconButton(
              tooltip: 'Reset 3D camera',
              icon: Icon(Icons.threesixty, color: SwiftTheme.accent),
              onPressed: () => setState(() {
                _yaw = 0.65;
                _pitch = 0.52;
              }),
            ),
          ),
        ],
      ),
    );
  }
}

class _Route3DOrbitPainter extends CustomPainter {
  final List<LatLng> route;
  final List<double> elevations;
  final double yaw;
  final double pitch;

  _Route3DOrbitPainter({
    required this.route,
    required this.elevations,
    required this.yaw,
    required this.pitch,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final minLat = route.map((p) => p.latitude).reduce(min);
    final maxLat = route.map((p) => p.latitude).reduce(max);
    final minLon = route.map((p) => p.longitude).reduce(min);
    final maxLon = route.map((p) => p.longitude).reduce(max);
    final midLat = (minLat + maxLat) / 2.0;
    final midLon = (minLon + maxLon) / 2.0;

    final span = max(max(maxLat - minLat, maxLon - minLon), 1e-5);
    final hasElev = elevations.length >= 2;
    final minAlt = hasElev ? elevations.reduce(min) : 0.0;
    final maxAlt = hasElev ? elevations.reduce(max) : 0.0;
    final altSpan = max(maxAlt - minAlt, 10.0);

    final scale = min(size.width, size.height) * 0.36;
    final center = Offset(size.width / 2, size.height * 0.56);

    Offset project(double x, double y, double z) {
      // Rotate around vertical Z-axis (yaw), then tilt by pitch.
      final rx = x * cos(yaw) - y * sin(yaw);
      final ry = x * sin(yaw) + y * cos(yaw);

      final py = ry * cos(pitch) - z * sin(pitch);
      final depth = ry * sin(pitch) + z * cos(pitch);
      final perspective = 3.2 / (3.2 - depth * 0.45);

      return Offset(
        center.dx + rx * scale * perspective,
        center.dy - py * scale * perspective - z * scale * 0.45,
      );
    }

    // Draw subtle 3D base grid on ground plane (z = 0).
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.06)
      ..strokeWidth = 1.0;
    for (int g = -4; g <= 4; g++) {
      final t = g * 0.25;
      canvas.drawLine(project(-1, t, 0), project(1, t, 0), gridPaint);
      canvas.drawLine(project(t, -1, 0), project(t, 1, 0), gridPaint);
    }

    final groundProjected = <Offset>[];
    final liftedProjected = <Offset>[];
    final alts = <double>[];

    for (int i = 0; i < route.length; i++) {
      final nx = ((route[i].longitude - midLon) / span) * 1.8;
      final ny = ((route[i].latitude - midLat) / span) * 1.8;
      final alt = (hasElev && i < elevations.length) ? elevations[i] : minAlt;
      final nz = hasElev ? ((alt - minAlt) / altSpan) * 0.85 : 0.0;

      groundProjected.add(project(nx, ny, 0));
      liftedProjected.add(project(nx, ny, nz));
      alts.add(alt);
    }

    // Ground shadow path.
    final shadowPath = Path()
      ..moveTo(groundProjected.first.dx, groundProjected.first.dy);
    for (int i = 1; i < groundProjected.length; i++) {
      shadowPath.lineTo(groundProjected[i].dx, groundProjected[i].dy);
    }
    canvas.drawPath(
      shadowPath,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.55)
        ..strokeWidth = 4.0
        ..style = PaintingStyle.stroke,
    );

    // Vertical drop-pillars from lifted ribbon down to ground shadow.
    final pillarStep = max(1, route.length ~/ 28);
    final pillarPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.14)
      ..strokeWidth = 1.0;
    if (hasElev) {
      for (int i = 0; i < route.length; i += pillarStep) {
        canvas.drawLine(groundProjected[i], liftedProjected[i], pillarPaint);
      }
    }

    // Elevation-colored 3D route segments.
    for (int i = 1; i < liftedProjected.length; i++) {
      final avgAlt = (alts[i - 1] + alts[i]) / 2.0;
      final color = hasElev
          ? RideMapWidgets.colorForElevation(avgAlt, minAlt, maxAlt)
          : SwiftTheme.accent;
      canvas.drawLine(
        liftedProjected[i - 1],
        liftedProjected[i],
        Paint()
          ..color = color
          ..strokeWidth = 3.8
          ..strokeCap = StrokeCap.round,
      );
    }

    // Start (green) & End (red) pins.
    canvas.drawCircle(
      liftedProjected.first,
      6,
      Paint()..color = Colors.greenAccent,
    );
    canvas.drawCircle(
      liftedProjected.last,
      6,
      Paint()..color = Colors.redAccent,
    );
  }

  @override
  bool shouldRepaint(_Route3DOrbitPainter oldDelegate) {
    return oldDelegate.yaw != yaw ||
        oldDelegate.pitch != pitch ||
        oldDelegate.route.length != route.length;
  }
}
