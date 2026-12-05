import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Utilities for parsing recorded routes and exporting/sharing rides as JSON or GPX.
class RideExportHelper {
  RideExportHelper._();

  /// Parses raw route entries (either `[lat, lon]` lists or `{latitude, longitude}` maps).
  static List<LatLng> parseRoutePoints(dynamic routeRaw) {
    if (routeRaw is! List) return [];
    final points = <LatLng>[];
    for (final item in routeRaw) {
      if (item is List && item.length >= 2) {
        points.add(LatLng(
          (item[0] as num).toDouble(),
          (item[1] as num).toDouble(),
        ));
      } else if (item is Map) {
        final lat = item['latitude'] ?? item['lat'];
        final lon = item['longitude'] ?? item['lng'] ?? item['lon'];
        if (lat != null && lon != null) {
          points.add(LatLng(
            (lat as num).toDouble(),
            (lon as num).toDouble(),
          ));
        }
      }
    }
    return points;
  }

  /// Generates GPX 1.1 XML from [points] and [dateStr].
  static String buildGpx(List<LatLng> points, String dateStr) {
    final buf = StringBuffer();
    buf.writeln('<?xml version="1.0" encoding="UTF-8"?>');
    buf.writeln(
        '<gpx version="1.1" creator="SwiftRide" xmlns="http://www.topografix.com/GPX/1/1">');
    buf.writeln('  <trk>');
    buf.writeln('    <name>SwiftRide $dateStr</name>');
    buf.writeln('    <trkseg>');
    for (final p in points) {
      buf.writeln(
          '      <trkpt lat="${p.latitude}" lon="${p.longitude}"></trkpt>');
    }
    buf.writeln('    </trkseg>');
    buf.writeln('  </trk>');
    buf.writeln('</gpx>');
    return buf.toString();
  }

  /// Shares the underlying JSON ride file if [ride['filePath']] is present.
  static Future<void> shareRideJson(Map<String, dynamic> ride) async {
    try {
      final filePath = ride['filePath'] as String?;
      if (filePath == null || !await File(filePath).exists()) return;
      final dateStr = ride['date'] as String? ?? DateTime.now().toIso8601String();
      final parsedDate = DateTime.tryParse(dateStr);
      final formattedDate = parsedDate != null
          ? DateFormat('MMM dd, yyyy').format(parsedDate)
          : dateStr;
      await Share.shareXFiles(
        [XFile(filePath)],
        subject: 'SwiftRide Export — $dateStr',
        text: 'My ride on $formattedDate',
      );
    } catch (e) {
      debugPrint('❌ Share error: $e');
    }
  }

  /// Exports [points] as a temporary GPX file and shares it.
  static Future<void> shareRideGpx(
    List<LatLng> points,
    String dateStr,
  ) async {
    if (points.isEmpty) return;
    try {
      final gpx = buildGpx(points, dateStr);
      final dir = await getApplicationDocumentsDirectory();
      final gpxFile = File('${dir.path}${Platform.pathSeparator}route_export.gpx');
      await gpxFile.writeAsString(gpx);
      await Share.shareXFiles(
        [XFile(gpxFile.path, mimeType: 'application/gpx+xml')],
        subject: 'SwiftRide GPX Route',
      );
    } catch (e) {
      debugPrint('❌ GPX share error: $e');
    }
  }
}
