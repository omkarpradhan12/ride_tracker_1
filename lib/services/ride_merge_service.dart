import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/gpx_exporter.dart';
import '../utils/ride_telemetry.dart';
import 'fuel_service.dart';
import 'ride_service.dart';
import 'settings_service.dart';

class CommuteCandidateGroup {
  final String suggestedName;
  final Map<String, dynamic>? existingStack;
  final List<Map<String, dynamic>> rides;

  const CommuteCandidateGroup({
    required this.suggestedName,
    this.existingStack,
    required this.rides,
  });
}

class CommuteBundleResult {
  final int stacksCreated;
  final int stacksUpdated;
  final int ridesBundled;
  final List<String> stackNames;

  const CommuteBundleResult({
    this.stacksCreated = 0,
    this.stacksUpdated = 0,
    this.ridesBundled = 0,
    this.stackNames = const [],
  });

  bool get didBundle => ridesBundled > 0;
}

class CombinePreviewSummary {
  final List<List<LatLng>> legRoutes;
  final List<LatLng> intermediatePoints;
  final double totalDistanceMeters;
  final double topSpeedKmH;
  final String formattedDuration;

  const CombinePreviewSummary({
    required this.legRoutes,
    required this.intermediatePoints,
    required this.totalDistanceMeters,
    required this.topSpeedKmH,
    required this.formattedDuration,
  });

  List<LatLng> get allPoints => [for (final leg in legRoutes) ...leg];
}

class RideMergeService {
  RideMergeService._();
  static final RideMergeService instance = RideMergeService._();

  static const String _keyLastAutoBundleAt = 'last_auto_bundle_at';
  static const int autoBundleIntervalDays = 10;
  static const double maxEndpointRadiusMeters = 350.0;
  static const double maxDistanceDiffRatio = 0.25;
  static const int minClusterRides = 3;
  static const double minCandidateDistanceMeters = 200.0;
  static const int maxTimeWindowMinutes = 90;

  static const Distance _distanceCalc = Distance();

  static String _baseName(String path) =>
      path.split(Platform.pathSeparator).last;

  static int _parseDurationSeconds(String? raw) {
    if (raw == null) return 0;
    final parts = raw.split(':');
    if (parts.length != 3) return 0;
    return (int.tryParse(parts[0]) ?? 0) * 3600 +
        (int.tryParse(parts[1]) ?? 0) * 60 +
        (int.tryParse(parts[2]) ?? 0);
  }

  static DateTime _rideEndTime(Map<String, dynamic> ride) {
    final raw = (ride['date'] ?? ride['startTime']) as String?;
    return raw != null ? (DateTime.tryParse(raw) ?? DateTime.now()) : DateTime.now();
  }

  static DateTime _rideStartTime(Map<String, dynamic> ride) {
    final explicit = ride['startDate'] as String?;
    if (explicit != null) {
      final parsed = DateTime.tryParse(explicit);
      if (parsed != null) return parsed;
    }
    final end = _rideEndTime(ride);
    final elapsedStr =
        (ride['totalElapsedDuration'] ?? ride['duration']) as String?;
    final secs = _parseDurationSeconds(elapsedStr);
    return end.subtract(Duration(seconds: secs));
  }

  static double _rideDistanceMeters(Map<String, dynamic> ride) =>
      ((ride['distance'] ?? ride['totalDistance']) as num?)?.toDouble() ?? 0.0;

  /// Computes a lightweight chronological preview of [selectedRides] without
  /// touching disk, including per-leg routes and grey junction points.
  CombinePreviewSummary buildCombinePreview(
    List<Map<String, dynamic>> selectedRides,
  ) {
    if (selectedRides.isEmpty) {
      return const CombinePreviewSummary(
        legRoutes: [],
        intermediatePoints: [],
        totalDistanceMeters: 0.0,
        topSpeedKmH: 0.0,
        formattedDuration: '00:00:00',
      );
    }

    final sorted = List<Map<String, dynamic>>.from(selectedRides)
      ..sort((a, b) => _rideStartTime(a).compareTo(_rideStartTime(b)));

    final legRoutes = <List<LatLng>>[];
    final intermediatePts = <LatLng>[];
    double totalDistance = 0.0;
    double topSpeed = 0.0;
    int movingSeconds = 0;

    void addIntermediateIfDistinct(LatLng pt) {
      for (final existing in intermediatePts) {
        if (_distanceCalc.as(LengthUnit.Meter, existing, pt) < 30.0) return;
      }
      intermediatePts.add(pt);
    }

    for (int i = 0; i < sorted.length; i++) {
      final r = sorted[i];
      totalDistance += _rideDistanceMeters(r);
      final ts = (r['topSpeed'] as num?)?.toDouble() ?? 0.0;
      if (ts > topSpeed) topSpeed = ts;
      movingSeconds += _parseDurationSeconds(r['duration'] as String?);

      for (final prevMid
          in RideExportHelper.parseRoutePoints(r['intermediatePoints'])) {
        addIntermediateIfDistinct(prevMid);
      }

      final pts = RideExportHelper.parseRoutePoints(r['route']);
      if (pts.isNotEmpty) {
        legRoutes.add(pts);
        if (sorted.length > 1) {
          if (i > 0) addIntermediateIfDistinct(pts.first);
          if (i < sorted.length - 1) addIntermediateIfDistinct(pts.last);
        }
      }
    }

    return CombinePreviewSummary(
      legRoutes: legRoutes,
      intermediatePoints: intermediatePts,
      totalDistanceMeters: totalDistance,
      topSpeedKmH: topSpeed,
      formattedDuration: formatRideDuration(Duration(seconds: movingSeconds)),
    );
  }

  /// Sequentially merges [selectedRides] into a single chronological trip file,
  /// updating `mileage_data.json` while keeping photo files intact.
  Future<File?> mergeRidesSequentially(
    List<Map<String, dynamic>> selectedRides, {
    required String name,
    bool deleteOriginals = true,
  }) async {
    if (selectedRides.length < 2) return null;

    final sorted = List<Map<String, dynamic>>.from(selectedRides)
      ..sort((a, b) => _rideStartTime(a).compareTo(_rideStartTime(b)));

    final combinedRoute = <List<dynamic>>[];
    final combinedSpeeds = <double>[];
    final combinedElevations = <double>[];
    final combinedPhotos = <dynamic>[];
    final intermediatePoints = <List<double>>[];

    double totalDistance = 0.0;
    double topSpeed = 0.0;
    int movingSeconds = 0;
    int elapsedSeconds = 0;
    double elevGain = 0.0;
    double elevLoss = 0.0;
    double? minElev;
    double? maxElev;

    void addIntermediateIfDistinct(LatLng pt) {
      for (final existing in intermediatePoints) {
        final d = _distanceCalc.as(
          LengthUnit.Meter,
          LatLng(existing[0], existing[1]),
          pt,
        );
        if (d < 30.0) return;
      }
      intermediatePoints.add([pt.latitude, pt.longitude]);
    }

    for (int rIdx = 0; rIdx < sorted.length; rIdx++) {
      final r = sorted[rIdx];
      totalDistance += _rideDistanceMeters(r);
      final ts = (r['topSpeed'] as num?)?.toDouble() ?? 0.0;
      if (ts > topSpeed) topSpeed = ts;

      final durSecs = _parseDurationSeconds(r['duration'] as String?);
      movingSeconds += durSecs;
      final totSecs = _parseDurationSeconds(
        (r['totalElapsedDuration'] ?? r['duration']) as String?,
      );
      elapsedSeconds += totSecs;

      // Preserve any intermediate junction points from previously merged legs.
      for (final prevMid
          in RideExportHelper.parseRoutePoints(r['intermediatePoints'])) {
        addIntermediateIfDistinct(prevMid);
      }

      final parsedPts = RideExportHelper.parseRoutePoints(r['route']);
      if (rIdx > 0 && parsedPts.isNotEmpty) {
        addIntermediateIfDistinct(parsedPts.first);
      }
      if (rIdx < sorted.length - 1 && parsedPts.isNotEmpty) {
        addIntermediateIfDistinct(parsedPts.last);
      }

      if (r['route'] is List) {
        final rawPts = r['route'] as List;
        // Pad bridge segment speed if joining two non-empty routes.
        if (combinedRoute.isNotEmpty &&
            rawPts.isNotEmpty &&
            combinedSpeeds.length == combinedRoute.length - 1) {
          combinedSpeeds.add(0.0);
        }
        for (final pt in rawPts) {
          if (pt is List && pt.length >= 2) {
            combinedRoute.add([pt[0], pt[1]]);
          }
        }
      }

      if (r['segmentSpeeds'] is List) {
        combinedSpeeds.addAll(
          (r['segmentSpeeds'] as List).map((e) => (e as num).toDouble()),
        );
      }
      if (r['elevations'] is List) {
        combinedElevations.addAll(
          (r['elevations'] as List).map((e) => (e as num).toDouble()),
        );
      }
      if (r['photos'] is List) {
        combinedPhotos.addAll(r['photos'] as List);
      }

      elevGain += (r['elevationGain'] as num?)?.toDouble() ?? 0.0;
      elevLoss += (r['elevationLoss'] as num?)?.toDouble() ?? 0.0;
      final rMin = (r['minElevation'] as num?)?.toDouble();
      final rMax = (r['maxElevation'] as num?)?.toDouble();
      if (rMin != null) minElev = minElev == null ? rMin : min(minElev, rMin);
      if (rMax != null) maxElev = maxElev == null ? rMax : max(maxElev, rMax);
    }

    final start = _rideStartTime(sorted.first);
    final end = _rideEndTime(sorted.last);
    final avgSpeed = movingSeconds > 0
        ? (totalDistance / 1000.0) / (movingSeconds / 3600.0)
        : 0.0;

    final mergedMap = <String, dynamic>{
      'name': name.trim(),
      'date': end.toIso8601String(),
      'startDate': start.toIso8601String(),
      'distance': totalDistance,
      'topSpeed': topSpeed,
      'avgSpeed': double.parse(avgSpeed.toStringAsFixed(1)),
      'duration': formatRideDuration(Duration(seconds: movingSeconds)),
      'totalElapsedDuration':
          formatRideDuration(Duration(seconds: elapsedSeconds)),
      'route': combinedRoute,
      'segmentSpeeds': combinedSpeeds,
      if (intermediatePoints.isNotEmpty)
        'intermediatePoints': intermediatePoints,
      if (combinedElevations.isNotEmpty) 'elevations': combinedElevations,
      if (minElev != null) ...{
        'elevationGain': double.parse(elevGain.toStringAsFixed(1)),
        'elevationLoss': double.parse(elevLoss.toStringAsFixed(1)),
        'minElevation': minElev,
        'maxElevation': maxElev,
      },
      'photos': combinedPhotos,
      'mergedFromCount': sorted.length,
    };

    final dir = await getApplicationDocumentsDirectory();
    final outFile = File(
      '${dir.path}${Platform.pathSeparator}ride_${end.millisecondsSinceEpoch + 1}.json',
    );
    await outFile.writeAsString(jsonEncode(mergedMap));

    if (deleteOriginals) {
      for (final r in sorted) {
        final filePath = r['filePath'] as String?;
        if (filePath != null) {
          final f = File(filePath);
          if (await f.exists()) {
            await f.delete();
          }
        }
        await FuelService.instance.removeRideFromMileageIndex(r);
      }
    }

    await FuelService.instance.recordRideDistance(mergedMap);
    return outFile;
  }

  /// Loads all `commute_*.json` stacks from app documents directory.
  Future<List<Map<String, dynamic>>> loadAllCommuteStacks({
    bool attachFilePath = false,
  }) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final files = dir.listSync().whereType<File>().where((f) {
        final name = _baseName(f.path);
        return name.startsWith('commute_') && name.endsWith('.json');
      }).toList();

      final stacks = <Map<String, dynamic>>[];
      for (final f in files) {
        try {
          final decoded = jsonDecode(await f.readAsString());
          if (decoded is Map<String, dynamic>) {
            if (attachFilePath) decoded['filePath'] = f.path;
            stacks.add(decoded);
          }
        } catch (e) {
          debugPrint('⚠️ Skipping invalid commute stack ${f.path}: $e');
        }
      }
      return stacks;
    } catch (e) {
      debugPrint('❌ Error loading commute stacks: $e');
      return [];
    }
  }

  Map<String, dynamic> _stripTransient(Map<String, dynamic> ride) {
    final copy = Map<String, dynamic>.from(ride);
    copy.remove('filePath');
    return copy;
  }

  /// Extracts lightweight anchor route & distance metadata so an empty
  /// commute bundle shell can continue matching future rides after runs expire.
  Map<String, dynamic> extractAnchorMetadata(Map<String, dynamic> run) {
    final pts = RideExportHelper.parseRoutePoints(run['route']);
    final startRaw = (run['startDate'] ?? run['date'] ?? run['startTime'])
        ?.toString();
    return {
      if (pts.length >= 2)
        'anchorRoute': pts.map((p) => [p.latitude, p.longitude]).toList(),
      'anchorDistanceMeters': _rideDistanceMeters(run),
      if (startRaw != null) 'anchorStartTime': startRaw,
    };
  }

  Map<String, dynamic>? _anchorRunForStack(Map<String, dynamic> stack) {
    final runs = (stack['runs'] as List?)?.whereType<Map>().toList() ?? [];
    if (runs.isNotEmpty) {
      return Map<String, dynamic>.from(runs.first);
    }
    final anchorRoute = stack['anchorRoute'];
    final anchorDist = (stack['anchorDistanceMeters'] as num?)?.toDouble();
    if (anchorRoute is List && anchorRoute.length >= 2 && anchorDist != null) {
      return <String, dynamic>{
        'route': anchorRoute,
        'distance': anchorDist,
        if (stack['anchorStartTime'] != null)
          'startDate': stack['anchorStartTime'],
      };
    }
    return null;
  }

  /// Creates a Superimposed Commute Stack from [selectedRides] and moves those
  /// ride files out of the main individual ride list while keeping `mileage_data.json`
  /// intact for every individual run.
  Future<File?> createCommuteStack(
    List<Map<String, dynamic>> selectedRides, {
    required String name,
    bool autoCreated = false,
  }) async {
    if (selectedRides.length < 2) return null;

    final runs = selectedRides.map(_stripTransient).toList()
      ..sort((a, b) => _rideEndTime(b).compareTo(_rideEndTime(a)));

    final dir = await getApplicationDocumentsDirectory();
    final id = 'commute_${DateTime.now().microsecondsSinceEpoch}';
    final stack = <String, dynamic>{
      'type': 'commute_stack',
      'id': id,
      'name': name.trim(),
      'createdAt': DateTime.now().toIso8601String(),
      'autoCreated': autoCreated,
      ...extractAnchorMetadata(runs.first),
      'runs': runs,
    };

    final file = File('${dir.path}${Platform.pathSeparator}$id.json');
    await file.writeAsString(jsonEncode(stack));

    for (final r in selectedRides) {
      final path = r['filePath'] as String?;
      if (path != null) {
        final orig = File(path);
        if (await orig.exists()) await orig.delete();
      }
    }
    return file;
  }

  Future<List<Map<String, dynamic>>> appendRidesToStack(
    Map<String, dynamic> stack,
    List<Map<String, dynamic>> incomingRides,
  ) async {
    final stackPath = stack['filePath'] as String?;
    final existingRuns = ((stack['runs'] as List?) ?? [])
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
    if (stackPath == null || incomingRides.isEmpty) return existingRuns;

    final seenDates = existingRuns
        .map((r) => (r['date'] ?? r['startTime'])?.toString())
        .whereType<String>()
        .toSet();

    for (final r in incomingRides) {
      final d = (r['date'] ?? r['startTime'])?.toString();
      if (d == null || !seenDates.contains(d)) {
        if (d != null) seenDates.add(d);
        existingRuns.add(_stripTransient(r));
      }
      final path = r['filePath'] as String?;
      if (path != null) {
        final orig = File(path);
        if (await orig.exists()) await orig.delete();
      }
    }

    existingRuns.sort((a, b) => _rideEndTime(b).compareTo(_rideEndTime(a)));
    if (stack['anchorRoute'] == null && existingRuns.isNotEmpty) {
      stack.addAll(extractAnchorMetadata(existingRuns.first));
    }
    stack['runs'] = existingRuns;
    final toSave = Map<String, dynamic>.from(stack)
      ..remove('filePath')
      ..['runs'] = existingRuns;

    await File(stackPath).writeAsString(jsonEncode(toSave));
    return existingRuns;
  }

  /// Returns whether an unbundled [ride] matches [stack]'s anchor route & distance.
  bool ridesMatchStack(
    Map<String, dynamic> ride,
    Map<String, dynamic> stack,
  ) {
    final anchor = _anchorRunForStack(stack);
    if (anchor == null) return false;
    return _ridesMatchCommute(
      ride,
      anchor,
      respectTimeWindow: false,
    );
  }

  bool _ridesMatchCommute(
    Map<String, dynamic> a,
    Map<String, dynamic> b, {
    required bool respectTimeWindow,
  }) {
    final ptsA = RideExportHelper.parseRoutePoints(a['route']);
    final ptsB = RideExportHelper.parseRoutePoints(b['route']);
    if (ptsA.length < 2 || ptsB.length < 2) return false;

    final distA = _rideDistanceMeters(a);
    final distB = _rideDistanceMeters(b);
    if (distA < minCandidateDistanceMeters || distB < minCandidateDistanceMeters) {
      return false;
    }

    final maxDist = max(distA, distB);
    if ((distA - distB).abs() / maxDist > maxDistanceDiffRatio) {
      return false;
    }

    final startDiff = _distanceCalc.as(LengthUnit.Meter, ptsA.first, ptsB.first);
    if (startDiff > maxEndpointRadiusMeters) return false;

    final endDiff = _distanceCalc.as(LengthUnit.Meter, ptsA.last, ptsB.last);
    if (endDiff > maxEndpointRadiusMeters) return false;

    if (respectTimeWindow) {
      final sa = _rideStartTime(a);
      final sb = _rideStartTime(b);
      final minA = sa.hour * 60 + sa.minute;
      final minB = sb.hour * 60 + sb.minute;
      final rawDiff = (minA - minB).abs();
      final wrappedDiff = min(rawDiff, 1440 - rawDiff);
      if (wrappedDiff > maxTimeWindowMinutes) return false;
    }

    return true;
  }

  String _suggestStackName(List<Map<String, dynamic>> rides) {
    final firstPts = RideExportHelper.parseRoutePoints(rides.first['route']);
    final isLoop = firstPts.length >= 2 &&
        _distanceCalc.as(LengthUnit.Meter, firstPts.first, firstPts.last) <=
            maxEndpointRadiusMeters;
    final avgMins = (rides
                .map((r) {
                  final st = _rideStartTime(r);
                  return st.hour * 60 + st.minute;
                })
                .reduce((a, b) => a + b) /
            rides.length)
        .round();
    final refDate = DateTime(2026, 1, 1, avgMins ~/ 60, avgMins % 60);
    final timeStr = DateFormat('hh:mm a').format(refDate);
    return isLoop ? 'Loop · $timeStr' : 'Commute · $timeStr';
  }

  /// Finds matching commute clusters among active rides without modifying disk.
  Future<List<CommuteCandidateGroup>> previewAutoBundleCandidates({
    bool respectTimeWindow = false,
  }) async {
    final rides = await RideService.instance.loadAllRides(attachFilePath: true);
    final stacks = await loadAllCommuteStacks(attachFilePath: true);

    final unbundledCandidates = rides.where((r) {
      final customName = (r['name'] as String?)?.trim() ?? '';
      if (customName.isNotEmpty) return false;
      final pts = RideExportHelper.parseRoutePoints(r['route']);
      return pts.length >= 2 && _rideDistanceMeters(r) >= minCandidateDistanceMeters;
    }).toList();

    final groups = <CommuteCandidateGroup>[];
    final assigned = <int>{};

    // First match against existing commute stacks (including empty shells).
    for (final stack in stacks) {
      final anchor = _anchorRunForStack(stack);
      if (anchor == null) continue;
      final matches = <Map<String, dynamic>>[];

      for (int i = 0; i < unbundledCandidates.length; i++) {
        if (assigned.contains(i)) continue;
        if (_ridesMatchCommute(
          unbundledCandidates[i],
          anchor,
          respectTimeWindow: respectTimeWindow,
        )) {
          assigned.add(i);
          matches.add(unbundledCandidates[i]);
        }
      }
      if (matches.isNotEmpty) {
        groups.add(
          CommuteCandidateGroup(
            suggestedName: (stack['name'] as String?) ?? 'Commute',
            existingStack: stack,
            rides: matches,
          ),
        );
      }
    }

    // Then cluster remaining rides into new stacks (>= 3 matching runs).
    for (int i = 0; i < unbundledCandidates.length; i++) {
      if (assigned.contains(i)) continue;
      final anchor = unbundledCandidates[i];
      final cluster = <int>[i];
      for (int j = i + 1; j < unbundledCandidates.length; j++) {
        if (assigned.contains(j)) continue;
        if (_ridesMatchCommute(
          unbundledCandidates[j],
          anchor,
          respectTimeWindow: respectTimeWindow,
        )) {
          cluster.add(j);
        }
      }

      if (cluster.length >= minClusterRides) {
        assigned.addAll(cluster);
        final clusterRides =
            cluster.map((idx) => unbundledCandidates[idx]).toList();
        groups.add(
          CommuteCandidateGroup(
            suggestedName: _suggestStackName(clusterRides),
            rides: clusterRides,
          ),
        );
      }
    }

    return groups;
  }

  /// Clusters repeated matching rides into Superimposed Commute Stacks.
  Future<CommuteBundleResult> bundleSimilarRides({
    bool respectTimeWindow = false,
    bool recordAutoRunTimestamp = false,
  }) async {
    final groups = await previewAutoBundleCandidates(
      respectTimeWindow: respectTimeWindow,
    );

    int created = 0;
    int updated = 0;
    int bundled = 0;
    final names = <String>[];

    for (final group in groups) {
      if (group.existingStack != null) {
        await appendRidesToStack(group.existingStack!, group.rides);
        updated++;
      } else {
        await createCommuteStack(
          group.rides,
          name: group.suggestedName,
          autoCreated: true,
        );
        created++;
      }
      bundled += group.rides.length;
      names.add(group.suggestedName);
    }

    if (recordAutoRunTimestamp) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _keyLastAutoBundleAt,
        DateTime.now().toIso8601String(),
      );
    }

    return CommuteBundleResult(
      stacksCreated: created,
      stacksUpdated: updated,
      ridesBundled: bundled,
      stackNames: names,
    );
  }

  /// Runs automatic 10-day commute clustering if enabled in Settings.
  Future<CommuteBundleResult> runAutoBundleIfNeeded({
    DateTime? nowOverride,
  }) async {
    if (!SettingsService.instance.autoBundleEnabled) {
      return const CommuteBundleResult();
    }
    final prefs = await SharedPreferences.getInstance();
    final now = nowOverride ?? DateTime.now();
    final rawLast = prefs.getString(_keyLastAutoBundleAt);
    if (rawLast == null) {
      // Seed baseline timestamp on first launch; user can trigger anytime via
      // the manual Bundle Commutes button.
      await prefs.setString(_keyLastAutoBundleAt, now.toIso8601String());
      return const CommuteBundleResult();
    }

    final lastRun = DateTime.tryParse(rawLast);
    if (lastRun != null &&
        now.difference(lastRun).inDays < autoBundleIntervalDays) {
      return const CommuteBundleResult();
    }

    return bundleSimilarRides(
      respectTimeWindow: SettingsService.instance.autoBundleTimeWindow,
      recordAutoRunTimestamp: true,
    );
  }

  Future<void> renameStack(Map<String, dynamic> stack, String newName) async {
    final path = stack['filePath'] as String?;
    if (path == null || newName.trim().isEmpty) return;
    final copy = Map<String, dynamic>.from(stack)
      ..remove('filePath')
      ..['name'] = newName.trim();
    await File(path).writeAsString(jsonEncode(copy));
  }

  Future<void> unbundleRunFromStack(
    Map<String, dynamic> stack,
    int runIndex,
  ) async {
    final path = stack['filePath'] as String?;
    if (path == null) return;
    final runs = ((stack['runs'] as List?) ?? [])
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
    if (runIndex < 0 || runIndex >= runs.length) return;

    final dir = await getApplicationDocumentsDirectory();
    final run = runs.removeAt(runIndex);
    final ts = _rideEndTime(run).millisecondsSinceEpoch;
    final outFile = File('${dir.path}${Platform.pathSeparator}ride_$ts.json');
    await outFile.writeAsString(jsonEncode(run));

    if (runs.isEmpty) {
      await File(path).delete();
    } else {
      final copy = Map<String, dynamic>.from(stack)
        ..remove('filePath')
        ..['runs'] = runs;
      await File(path).writeAsString(jsonEncode(copy));
    }
  }

  Future<void> unbundleAllFromStack(Map<String, dynamic> stack) async {
    final path = stack['filePath'] as String?;
    if (path == null) return;
    final runs = ((stack['runs'] as List?) ?? [])
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
    final dir = await getApplicationDocumentsDirectory();

    for (final run in runs) {
      final ts = _rideEndTime(run).millisecondsSinceEpoch;
      final outFile = File('${dir.path}${Platform.pathSeparator}ride_$ts.json');
      if (!await outFile.exists()) {
        await outFile.writeAsString(jsonEncode(run));
      }
    }
    final stackFile = File(path);
    if (await stackFile.exists()) await stackFile.delete();
  }

  Future<void> deleteStack(Map<String, dynamic> stack) async {
    final path = stack['filePath'] as String?;
    final runs = ((stack['runs'] as List?) ?? [])
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
    for (final r in runs) {
      await RideService.instance.deleteRideAndPhotos(r);
    }
    if (path != null) {
      final f = File(path);
      if (await f.exists()) await f.delete();
    }
  }
}
