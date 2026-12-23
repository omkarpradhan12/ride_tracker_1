import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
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

/// Pure-Flutter 3D perspective orbit viewer with a synced tilted OSM/Terrain
/// map floor, dynamic horizon sky backdrop, and elevation curtain.
/// Supports 360° yaw, overhead-to-below-horizon tilt (locked against 260°+ flips),
/// and pinch-to-zoom.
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
  static const double _defaultYaw = -0.55;
  static const double _defaultTilt = 0.96; // 0 = top-down, pi/2 = horizon
  static const double _defaultZoom = 1.0;
  static const double _minTilt = 0.0; // Pure overhead top-down
  static const double _maxTilt = 1.78; // ~12° below level horizon (no flip)

  double _yaw = _defaultYaw;
  double _tilt = _defaultTilt;
  double _zoom = _defaultZoom;
  double _gestureStartZoom = _defaultZoom;
  bool _showMapFloor = true;

  void _resetCamera() {
    setState(() {
      _yaw = _defaultYaw;
      _tilt = _defaultTilt;
      _zoom = _defaultZoom;
    });
  }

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
    final tiltFromHorizonDeg =
        ((pi / 2.0 - _tilt) * 180.0 / pi).round();

    return ClipRect(
      child: ListenableBuilder(
        listenable: SettingsService.instance,
        builder: (context, _) {
          final mapStyle = SettingsService.instance.mapLayerStyle;
          return LayoutBuilder(
            builder: (context, constraints) {
              final width =
                  constraints.maxWidth.isFinite && constraints.maxWidth > 0
                      ? constraints.maxWidth
                      : 400.0;
              final height =
                  constraints.maxHeight.isFinite && constraints.maxHeight > 0
                      ? constraints.maxHeight
                      : 400.0;
              final geometry = _OrbitGeometry.fromRoute(
                route: widget.route,
                elevations: widget.elevations,
                viewportSize: Size(width, height),
              );
              final matrix = geometry.buildTransform(_yaw, _tilt, _zoom);

              return Stack(
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _Route3DHorizonPainter(
                        tilt: _tilt,
                        camDist: geometry.camDist,
                      ),
                    ),
                  ),
                  if (_showMapFloor)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: Center(
                          child: Transform(
                            alignment: Alignment.center,
                            transform: matrix,
                            child: OverflowBox(
                              maxWidth: geometry.slabSize,
                              maxHeight: geometry.slabSize,
                              minWidth: geometry.slabSize,
                              minHeight: geometry.slabSize,
                              child: SizedBox(
                                width: geometry.slabSize,
                                height: geometry.slabSize,
                                child: ShaderMask(
                                  blendMode: BlendMode.dstIn,
                                  shaderCallback: (bounds) =>
                                      const RadialGradient(
                                    colors: [
                                      Colors.white,
                                      Colors.white,
                                      Colors.transparent,
                                    ],
                                    stops: [0.0, 0.56, 0.96],
                                  ).createShader(bounds),
                                  child: FlutterMap(
                                    key: ValueKey(
                                      '${geometry.center.latitude.toStringAsFixed(4)}_${geometry.center.longitude.toStringAsFixed(4)}_${geometry.mapZoom.toStringAsFixed(2)}',
                                    ),
                                    options: MapOptions(
                                      initialCenter: geometry.center,
                                      initialZoom: geometry.mapZoom,
                                      backgroundColor: const Color(0xFF101622),
                                      interactionOptions:
                                          const InteractionOptions(
                                        flags: InteractiveFlag.none,
                                      ),
                                    ),
                                    children: [
                                      RideMapWidgets.osmTileLayer(
                                        style: mapStyle,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onDoubleTap: _resetCamera,
                      onScaleStart: (_) => _gestureStartZoom = _zoom,
                      onScaleUpdate: (details) {
                        setState(() {
                          _yaw -= details.focalPointDelta.dx * 0.009;
                          _tilt = (_tilt - details.focalPointDelta.dy * 0.008)
                              .clamp(_minTilt, _maxTilt);
                          if ((details.scale - 1.0).abs() > 0.002) {
                            _zoom =
                                (_gestureStartZoom * details.scale).clamp(0.55, 2.2);
                          }
                        });
                      },
                      child: CustomPaint(
                        painter: _Route3DOrbitPainter(
                          route: widget.route,
                          elevations: widget.elevations,
                          geometry: geometry,
                          transform: matrix,
                          showGrid: !_showMapFloor,
                        ),
                        size: Size(width, height),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 8,
                    left: 10,
                    right: 8,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: IgnorePointer(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: SwiftTheme.surface.withValues(alpha: 0.86),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: SwiftTheme.borderSubtle,
                                  ),
                                ),
                                child: Text(
                                  hasElevation
                                      ? 'Drag to orbit & tilt 3D terrain ribbon'
                                      : '3D Orbit • Pinch to zoom, double-tap to reset',
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 11,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (_showMapFloor)
                          RideMapWidgets.mapLayerPill(
                            currentStyle: mapStyle,
                            onSelected: (s) =>
                                SettingsService.instance.setMapLayerStyle(s),
                          ),
                        const SizedBox(width: 6),
                        Tooltip(
                          message: _showMapFloor
                              ? 'Switch to minimal 3D grid'
                              : 'Show 3D map floor',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(18),
                            onTap: () =>
                                setState(() => _showMapFloor = !_showMapFloor),
                            child: Container(
                              padding: const EdgeInsets.all(7),
                              decoration: BoxDecoration(
                                color: SwiftTheme.surface.withValues(alpha: 0.88),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: _showMapFloor
                                      ? SwiftTheme.borderAccent
                                      : SwiftTheme.borderSubtle,
                                ),
                              ),
                              child: Icon(
                                _showMapFloor ? Icons.grid_on : Icons.map,
                                color: SwiftTheme.accent,
                                size: 17,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          tooltip: 'Reset 3D camera',
                          style: IconButton.styleFrom(
                            backgroundColor:
                                SwiftTheme.surface.withValues(alpha: 0.88),
                          ),
                          icon: Icon(
                            Icons.threesixty,
                            color: SwiftTheme.accent,
                            size: 19,
                          ),
                          onPressed: _resetCamera,
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    left: 12,
                    bottom: 10,
                    child: IgnorePointer(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: SwiftTheme.surface.withValues(alpha: 0.8),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: SwiftTheme.borderSubtle),
                        ),
                        child: Text(
                          'Angle $tiltFromHorizonDeg° • ${_zoom.toStringAsFixed(1)}x',
                          style: const TextStyle(
                            color: Colors.white60,
                            fontSize: 10,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

class _OrbitGeometry {
  final LatLng center;
  final double midMx;
  final double midMy;
  final double mapZoom;
  final double worldPx;
  final double slabSize;
  final double camDist;
  final double gridRadius;
  final double elevScalePx;
  final double minAlt;
  final double maxAlt;
  final double altSpan;
  final bool hasElev;

  const _OrbitGeometry({
    required this.center,
    required this.midMx,
    required this.midMy,
    required this.mapZoom,
    required this.worldPx,
    required this.slabSize,
    required this.camDist,
    required this.gridRadius,
    required this.elevScalePx,
    required this.minAlt,
    required this.maxAlt,
    required this.altSpan,
    required this.hasElev,
  });

  static double _mercatorX(double lon) => (lon + 180.0) / 360.0;

  static double _mercatorY(double lat) {
    final clamped = lat.clamp(-85.05112878, 85.05112878);
    final rad = clamped * pi / 180.0;
    return (1.0 - log(tan(rad) + 1.0 / cos(rad)) / pi) / 2.0;
  }

  static LatLng _fromMercator(double mx, double my) {
    final lon = mx * 360.0 - 180.0;
    final n = pi * (1.0 - 2.0 * my);
    final lat = atan(0.5 * (exp(n) - exp(-n))) * 180.0 / pi;
    return LatLng(lat, lon);
  }

  factory _OrbitGeometry.fromRoute({
    required List<LatLng> route,
    required List<double> elevations,
    required Size viewportSize,
  }) {
    double minMx = double.infinity;
    double maxMx = -double.infinity;
    double minMy = double.infinity;
    double maxMy = -double.infinity;

    for (final p in route) {
      final mx = _mercatorX(p.longitude);
      final my = _mercatorY(p.latitude);
      if (mx < minMx) minMx = mx;
      if (mx > maxMx) maxMx = mx;
      if (my < minMy) minMy = my;
      if (my > maxMy) maxMy = my;
    }

    final midMx = (minMx + maxMx) / 2.0;
    final midMy = (minMy + maxMy) / 2.0;
    final center = _fromMercator(midMx, midMy);

    final minDim = min(viewportSize.width, viewportSize.height);
    final maxDim = max(viewportSize.width, viewportSize.height);
    final slabSize = min(maxDim * 1.65, 820.0);
    final targetSpanPx = max(minDim * 0.56, 120.0);
    final mercSpan = max(maxMx - minMx, maxMy - minMy).clamp(1e-7, 1.0);
    final mapZoom =
        (log(targetSpanPx / (mercSpan * 256.0)) / ln2).clamp(4.0, 17.5);
    final worldPx = 256.0 * pow(2.0, mapZoom).toDouble();
    final camDist = max(slabSize * 1.45, 1150.0);

    final hasElev = elevations.length >= 2;
    final minAlt = hasElev ? elevations.reduce(min) : 0.0;
    final maxAlt = hasElev ? elevations.reduce(max) : 0.0;
    final altSpan = max(maxAlt - minAlt, 10.0);

    return _OrbitGeometry(
      center: center,
      midMx: midMx,
      midMy: midMy,
      mapZoom: mapZoom,
      worldPx: worldPx,
      slabSize: slabSize,
      camDist: camDist,
      gridRadius: minDim * 0.36,
      elevScalePx: minDim * 0.28,
      minAlt: minAlt,
      maxAlt: maxAlt,
      altSpan: altSpan,
      hasElev: hasElev,
    );
  }

  Matrix4 buildTransform(double yaw, double tilt, double zoom) {
    final m = Matrix4.identity()
      ..setEntry(3, 2, -1.0 / camDist)
      ..rotateX(tilt);
    m.multiply(Matrix4.diagonal3Values(zoom, zoom, zoom));
    m.rotateZ(yaw);
    return m;
  }

  Offset localGroundOffset(LatLng p) {
    return Offset(
      (_mercatorX(p.longitude) - midMx) * worldPx,
      (_mercatorY(p.latitude) - midMy) * worldPx,
    );
  }

  double localZForElevation(double alt) {
    if (!hasElev) return 0.0;
    return ((alt - minAlt) / altSpan) * elevScalePx;
  }
}

class _Route3DHorizonPainter extends CustomPainter {
  final double tilt;
  final double camDist;

  _Route3DHorizonPainter({
    required this.tilt,
    required this.camDist,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final centerY = size.height / 2.0;
    final horizonY = tilt > 0.08
        ? centerY - camDist * cos(tilt) / sin(tilt)
        : -size.height * 4.0;

    final skyFraction =
        ((horizonY + 18.0) / size.height).clamp(0.0, 1.0);

    // Paint sky-to-horizon-to-ground gradient whose horizon line tracks pitch.
    if (skyFraction <= 0.001) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = const Color(0xFF0C111B),
      );
      return;
    }

    final horizonBandTop = (skyFraction - 0.10).clamp(0.0, 1.0);
    final groundTransition = (skyFraction + 0.08).clamp(0.0, 1.0);

    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(size.width / 2, 0),
          Offset(size.width / 2, size.height),
          const [
            Color(0xFF0D1729),
            Color(0xFF1A2B45),
            Color(0xFF283E59),
            Color(0xFF0F141F),
            Color(0xFF090C12),
          ],
          [
            0.0,
            horizonBandTop,
            skyFraction,
            groundTransition,
            1.0,
          ],
        ),
    );

    if (horizonY >= -10 && horizonY <= size.height + 10) {
      canvas.drawLine(
        Offset(0, horizonY),
        Offset(size.width, horizonY),
        Paint()
          ..color = SwiftTheme.accent.withValues(alpha: 0.22)
          ..strokeWidth = 1.2,
      );
    }
  }

  @override
  bool shouldRepaint(_Route3DHorizonPainter oldDelegate) {
    return oldDelegate.tilt != tilt || oldDelegate.camDist != camDist;
  }
}

class _Route3DOrbitPainter extends CustomPainter {
  final List<LatLng> route;
  final List<double> elevations;
  final _OrbitGeometry geometry;
  final Matrix4 transform;
  final bool showGrid;

  _Route3DOrbitPainter({
    required this.route,
    required this.elevations,
    required this.geometry,
    required this.transform,
    required this.showGrid,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2.0, size.height / 2.0);
    final v = transform.storage;

    Offset project(double x, double y, double z) {
      final tx = v[0] * x + v[4] * y + v[8] * z + v[12];
      final ty = v[1] * x + v[5] * y + v[9] * z + v[13];
      final tw = v[3] * x + v[7] * y + v[11] * z + v[15];
      final safeW = tw < 0.18 ? 0.18 : tw;
      return Offset(center.dx + tx / safeW, center.dy + ty / safeW);
    }

    final r = geometry.gridRadius;
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: showGrid ? 0.09 : 0.035)
      ..strokeWidth = 1.0;
    for (int g = -4; g <= 4; g++) {
      final c = (g / 4.0) * r;
      canvas.drawLine(project(-r, c, 0), project(r, c, 0), gridPaint);
      canvas.drawLine(project(c, -r, 0), project(c, r, 0), gridPaint);
    }

    // Compass markers on ground perimeter ring (North is -Y in map coords).
    _drawCompassLabel(canvas, project(0, -r * 1.12, 0), 'N',
        color: SwiftTheme.accent);
    _drawCompassLabel(canvas, project(r * 1.12, 0, 0), 'E');
    _drawCompassLabel(canvas, project(0, r * 1.12, 0), 'S');
    _drawCompassLabel(canvas, project(-r * 1.12, 0, 0), 'W');

    final groundProjected = <Offset>[];
    final liftedProjected = <Offset>[];
    final alts = <double>[];

    for (int i = 0; i < route.length; i++) {
      final xy = geometry.localGroundOffset(route[i]);
      final alt = (geometry.hasElev && i < elevations.length)
          ? elevations[i]
          : geometry.minAlt;
      final pz = geometry.localZForElevation(alt);

      groundProjected.add(project(xy.dx, xy.dy, 0));
      liftedProjected.add(project(xy.dx, xy.dy, pz));
      alts.add(alt);
    }

    // Translucent terrain curtain connecting elevated path down to ground route.
    if (geometry.hasElev) {
      for (int i = 1; i < liftedProjected.length; i++) {
        final avgAlt = (alts[i - 1] + alts[i]) / 2.0;
        final color = RideMapWidgets.colorForElevation(
          avgAlt,
          geometry.minAlt,
          geometry.maxAlt,
        );
        final quad = Path()
          ..moveTo(groundProjected[i - 1].dx, groundProjected[i - 1].dy)
          ..lineTo(liftedProjected[i - 1].dx, liftedProjected[i - 1].dy)
          ..lineTo(liftedProjected[i].dx, liftedProjected[i].dy)
          ..lineTo(groundProjected[i].dx, groundProjected[i].dy)
          ..close();
        canvas.drawPath(
          quad,
          Paint()
            ..color = color.withValues(alpha: 0.24)
            ..style = PaintingStyle.fill,
        );
      }
    }

    // Ground route shadow & road alignment trace.
    final shadowPath = Path()
      ..moveTo(groundProjected.first.dx, groundProjected.first.dy);
    for (int i = 1; i < groundProjected.length; i++) {
      shadowPath.lineTo(groundProjected[i].dx, groundProjected[i].dy);
    }
    canvas.drawPath(
      shadowPath,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.55)
        ..strokeWidth = 5.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );

    // Vertical drop-pillars from lifted ribbon down to ground shadow.
    final pillarStep = max(1, route.length ~/ 28);
    final pillarPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.22)
      ..strokeWidth = 1.0;
    if (geometry.hasElev) {
      for (int i = 0; i < route.length; i += pillarStep) {
        canvas.drawLine(groundProjected[i], liftedProjected[i], pillarPaint);
      }
    }

    // Dark outline + elevation-colored 3D route segments.
    for (int i = 1; i < liftedProjected.length; i++) {
      final avgAlt = (alts[i - 1] + alts[i]) / 2.0;
      final color = geometry.hasElev
          ? RideMapWidgets.colorForElevation(
              avgAlt,
              geometry.minAlt,
              geometry.maxAlt,
            )
          : SwiftTheme.accent;
      canvas.drawLine(
        liftedProjected[i - 1],
        liftedProjected[i],
        Paint()
          ..color = Colors.black.withValues(alpha: 0.65)
          ..strokeWidth = 5.8
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawLine(
        liftedProjected[i - 1],
        liftedProjected[i],
        Paint()
          ..color = color
          ..strokeWidth = 3.8
          ..strokeCap = StrokeCap.round,
      );
    }

    // Start (green) & End (red) pins on lifted route + anchor dots on map.
    canvas.drawCircle(
      groundProjected.first,
      3.5,
      Paint()..color = Colors.greenAccent.withValues(alpha: 0.75),
    );
    canvas.drawCircle(
      groundProjected.last,
      3.5,
      Paint()..color = Colors.redAccent.withValues(alpha: 0.75),
    );
    canvas.drawCircle(
      liftedProjected.first,
      6.5,
      Paint()..color = Colors.greenAccent,
    );
    canvas.drawCircle(
      liftedProjected.last,
      6.5,
      Paint()..color = Colors.redAccent,
    );
  }

  void _drawCompassLabel(
    Canvas canvas,
    Offset pos,
    String letter, {
    Color color = Colors.white54,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: letter,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: ui.TextDirection.ltr,
    )..layout();
    tp.paint(canvas, pos - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(_Route3DOrbitPainter oldDelegate) {
    return oldDelegate.transform != transform ||
        oldDelegate.showGrid != showGrid ||
        oldDelegate.route.length != route.length;
  }
}
