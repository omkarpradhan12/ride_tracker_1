import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/ride_photo.dart';
import '../services/settings_service.dart';
import '../theme/app_theme.dart';

/// Shared map building blocks (OSM / Dark / Terrain layers, 3D-lifted elevation
/// ribbons, speed-heatmap polylines, markers).
class RideMapWidgets {
  RideMapWidgets._();

  static const List<double> _darkCockpitMatrix = <double>[
    -0.88, 0, 0, 0, 232,
    0, -0.88, 0, 0, 234,
    0, 0, -0.82, 0, 240,
    0, 0, 0, 1, 0,
  ];

  static TileLayer osmTileLayer({MapLayerStyle? style}) {
    final activeStyle = style ?? SettingsService.instance.mapLayerStyle;
    final isTerrain = activeStyle == MapLayerStyle.terrain;
    final isDark = activeStyle == MapLayerStyle.dark;

    return TileLayer(
      urlTemplate: isTerrain
          ? 'https://a.tile.opentopomap.org/{z}/{x}/{y}.png'
          : 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
      tileProvider: NetworkTileProvider(
        headers: {'User-Agent': 'SwiftRide/1.0'},
      ),
      tileBuilder: isDark
          ? (context, tileWidget, tile) => ColorFiltered(
                colorFilter: const ColorFilter.matrix(_darkCockpitMatrix),
                child: tileWidget,
              )
          : null,
    );
  }

  static Widget mapLayerPill({
    required MapLayerStyle currentStyle,
    required ValueChanged<MapLayerStyle> onSelected,
  }) {
    return PopupMenuButton<MapLayerStyle>(
      tooltip: 'Switch map style',
      color: SwiftTheme.surfaceElevated,
      onSelected: onSelected,
      itemBuilder: (_) => MapLayerStyle.values
          .map(
            (s) => PopupMenuItem<MapLayerStyle>(
              value: s,
              child: Row(
                children: [
                  Icon(
                    s == MapLayerStyle.terrain
                        ? Icons.terrain
                        : (s == MapLayerStyle.dark
                            ? Icons.dark_mode
                            : Icons.map_outlined),
                    color: s == currentStyle
                        ? SwiftTheme.accent
                        : Colors.white54,
                    size: 18,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    s.label,
                    style: TextStyle(
                      color: s == currentStyle
                          ? SwiftTheme.accent
                          : Colors.white,
                      fontWeight: s == currentStyle
                          ? FontWeight.bold
                          : FontWeight.normal,
                    ),
                  ),
                ],
              ),
            ),
          )
          .toList(),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: SwiftTheme.surface.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: SwiftTheme.borderAccent),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              currentStyle == MapLayerStyle.terrain
                  ? Icons.terrain
                  : (currentStyle == MapLayerStyle.dark
                      ? Icons.dark_mode
                      : Icons.map_outlined),
              color: SwiftTheme.accent,
              size: 15,
            ),
            const SizedBox(width: 5),
            Text(
              currentStyle.label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Widget circleIcon(Color bg, IconData icon) => Container(
        decoration: BoxDecoration(
          color: bg,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2),
        ),
        child: Icon(icon, color: Colors.white, size: 16),
      );

  static Widget intermediatePin() => Container(
        decoration: BoxDecoration(
          color: Colors.grey.shade700,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white70, width: 1.5),
        ),
        child: const Icon(Icons.commit, color: Colors.white70, size: 13),
      );

  static Widget photoMarker(RidePhoto photo) {
    return SizedBox(
      width: 54,
      height: 64,
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          Positioned(
            bottom: 0,
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: SwiftTheme.accent,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
              child: const Icon(Icons.photo, color: Colors.black, size: 22),
            ),
          ),
          Positioned(
            top: 0,
            child: Container(
              width: 50,
              height: 42,
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white, width: 2),
              ),
              clipBehavior: Clip.hardEdge,
              child: Image.file(
                File(photo.filePath),
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(
                  color: Colors.deepPurpleAccent,
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.photo_camera,
                    color: Colors.white,
                    size: 16,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static Color colorForElevation(double alt, double minAlt, double maxAlt) {
    final span = maxAlt - minAlt;
    final t = span > 0.5 ? ((alt - minAlt) / span).clamp(0.0, 1.0) : 0.5;
    if (t < 0.33) {
      return Color.lerp(
        const Color(0xFF26C6DA),
        const Color(0xFF66BB6A),
        t / 0.33,
      )!;
    } else if (t < 0.66) {
      return Color.lerp(
        const Color(0xFF66BB6A),
        const Color(0xFFFFA726),
        (t - 0.33) / 0.33,
      )!;
    } else {
      return Color.lerp(
        const Color(0xFFFFA726),
        const Color(0xFFFF5252),
        (t - 0.66) / 0.34,
      )!;
    }
  }

  /// Builds a 3D-esque elevation ribbon: a soft ground shadow on the true
  /// route plus an altitude-lifted, elevation-colored ribbon above it.
  static List<Polyline> build3dElevationPolylines(
    List<LatLng> route,
    List<double> elevations,
  ) {
    if (route.length < 2) return const [];
    if (elevations.length < 2) {
      return [
        Polyline(
          points: route,
          color: Colors.black.withValues(alpha: 0.45),
          strokeWidth: 8.0,
        ),
        Polyline(
          points: route,
          color: const Color(0xFF26C6DA),
          strokeWidth: 5.0,
        ),
      ];
    }

    final count = min(route.length, elevations.length);
    final usableElevs = elevations.take(count).toList();
    final minAlt = usableElevs.reduce(min);
    final maxAlt = usableElevs.reduce(max);
    final altSpan = max(maxAlt - minAlt, 10.0);

    final minLat = route.map((p) => p.latitude).reduce(min);
    final maxLat = route.map((p) => p.latitude).reduce(max);
    final routeSpan = maxLat - minLat;
    final maxLiftDeg = (routeSpan * 0.14).clamp(0.00022, 0.0018);

    final liftedPoints = <LatLng>[];
    for (int i = 0; i < count; i++) {
      final norm = ((usableElevs[i] - minAlt) / altSpan).clamp(0.0, 1.0);
      liftedPoints.add(
        LatLng(route[i].latitude + norm * maxLiftDeg, route[i].longitude),
      );
    }

    final polylines = <Polyline>[
      // Ground shadow at exact GPS path
      Polyline(
        points: route.take(count).toList(),
        color: Colors.black.withValues(alpha: 0.45),
        strokeWidth: 7.5,
      ),
      // Dark rim beneath the floating ribbon for 3D depth
      Polyline(
        points: liftedPoints,
        color: Colors.black.withValues(alpha: 0.85),
        strokeWidth: 7.0,
      ),
    ];

    for (int i = 1; i < count; i++) {
      final avgAlt = (usableElevs[i - 1] + usableElevs[i]) / 2.0;
      polylines.add(
        Polyline(
          points: [liftedPoints[i - 1], liftedPoints[i]],
          color: colorForElevation(avgAlt, minAlt, maxAlt),
          strokeWidth: 4.8,
        ),
      );
    }

    return polylines;
  }

  /// Builds speed-colored polylines, batching consecutive segments with the
  /// same color and adding a black outline on >75 km/h segments.
  static List<Polyline> buildHeatmapPolylines(
    List<LatLng> route,
    List<double> segmentSpeeds, {
    bool fallbackSolidIfNoSpeeds = false,
  }) {
    if (route.length < 2) return const [];
    if (segmentSpeeds.isEmpty && fallbackSolidIfNoSpeeds) {
      return [
        Polyline(
          points: route,
          color: SwiftTheme.accent,
          strokeWidth: 5.0,
        ),
      ];
    }

    final count = min(segmentSpeeds.length, route.length - 1);
    if (count <= 0) return const [];

    final polylines = <Polyline>[];

    // First pass: batched black outline strokes for high-speed (>75 km/h) runs.
    List<LatLng>? currentOutline;
    for (int i = 1; i <= count; i++) {
      if (segmentSpeeds[i - 1] > 75) {
        currentOutline ??= [route[i - 1]];
        currentOutline.add(route[i]);
      } else if (currentOutline != null) {
        polylines.add(Polyline(
          points: currentOutline,
          color: Colors.black,
          strokeWidth: 7.0,
        ));
        currentOutline = null;
      }
    }
    if (currentOutline != null) {
      polylines.add(Polyline(
        points: currentOutline,
        color: Colors.black,
        strokeWidth: 7.0,
      ));
    }

    // Second pass: batched colored segments grouped by consecutive identical color.
    Color? currentColor;
    List<LatLng> currentRun = [];
    for (int i = 1; i <= count; i++) {
      final color =
          SettingsService.instance.getColorForSpeed(segmentSpeeds[i - 1]);
      if (currentColor == null) {
        currentColor = color;
        currentRun = [route[i - 1], route[i]];
      } else if (currentColor == color) {
        currentRun.add(route[i]);
      } else {
        polylines.add(Polyline(
          points: currentRun,
          color: currentColor,
          strokeWidth: 5.0,
        ));
        currentColor = color;
        currentRun = [route[i - 1], route[i]];
      }
    }
    if (currentColor != null && currentRun.length >= 2) {
      polylines.add(Polyline(
        points: currentRun,
        color: currentColor,
        strokeWidth: 5.0,
      ));
    }

    return polylines;
  }
}
