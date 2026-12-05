import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/ride_photo.dart';
import '../services/settings_service.dart';

/// Shared map building blocks (OSM tile layer, speed-heatmap polylines, markers).
class RideMapWidgets {
  RideMapWidgets._();

  static TileLayer osmTileLayer() => TileLayer(
        urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        tileProvider: NetworkTileProvider(
          headers: {'User-Agent': 'SwiftRide/1.0'},
        ),
      );

  static Widget circleIcon(Color bg, IconData icon) => Container(
        decoration: BoxDecoration(
          color: bg,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2),
        ),
        child: Icon(icon, color: Colors.white, size: 16),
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
                color: Colors.orangeAccent,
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
                  child: const Icon(Icons.photo_camera,
                      color: Colors.white, size: 16),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Builds speed-colored polylines, adding a black outline on >75 km/h segments.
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
          color: Colors.orangeAccent,
          strokeWidth: 5.0,
        ),
      ];
    }

    final polylines = <Polyline>[];
    final count = min(segmentSpeeds.length, route.length - 1);
    for (int i = 1; i <= count; i++) {
      final speed = segmentSpeeds[i - 1];
      if (speed > 75) {
        polylines.add(Polyline(
          points: [route[i - 1], route[i]],
          color: Colors.black,
          strokeWidth: 7.0,
        ));
      }
      polylines.add(Polyline(
        points: [route[i - 1], route[i]],
        color: SettingsService.instance.getColorForSpeed(speed),
        strokeWidth: 5.0,
      ));
    }
    return polylines;
  }
}
