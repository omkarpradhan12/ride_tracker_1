import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fuel_service.dart';
import 'ride_service.dart';

class MonthlyExportOutcome {
  final List<String> exportedMonthLabels;
  final int exportedRideCount;
  final List<File> reportFiles;
  final bool savedToFallbackDir;

  const MonthlyExportOutcome({
    required this.exportedMonthLabels,
    required this.exportedRideCount,
    required this.reportFiles,
    this.savedToFallbackDir = false,
  });

  bool get didExport => exportedRideCount > 0 && reportFiles.isNotEmpty;
}

class MonthlyReportService extends ChangeNotifier {
  MonthlyReportService._();
  static final MonthlyReportService instance = MonthlyReportService._();

  static const String _prefLastExportMonth = 'last_auto_export_month';
  static const String _prefAutoExportEnabled = 'auto_export_enabled';
  static const String _reportPrefix = 'swiftride_report_';

  bool _isRunning = false;
  bool get isRunning => _isRunning;

  Future<bool> isAutoExportEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefAutoExportEnabled) ?? true;
  }

  Future<void> setAutoExportEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefAutoExportEnabled, enabled);
    notifyListeners();
  }

  /// Checks if there are completed previous-month rides on disk and
  /// automatically exports each completed month into a JSON report file,
  /// then removes those rides and their local photos from the app while
  /// preserving fuel mileage in `mileage_data.json`.
  Future<MonthlyExportOutcome> runAutoExportIfNeeded({DateTime? now}) async {
    if (_isRunning) {
      return const MonthlyExportOutcome(
        exportedMonthLabels: [],
        exportedRideCount: 0,
        reportFiles: [],
      );
    }

    try {
      final enabled = await isAutoExportEnabled();
      if (!enabled) {
        return const MonthlyExportOutcome(
          exportedMonthLabels: [],
          exportedRideCount: 0,
          reportFiles: [],
        );
      }

      _isRunning = true;
      notifyListeners();

      final current = now ?? DateTime.now();
      final allRides = await RideService.instance.loadAllRides(
        attachFilePath: true,
      );

      final Map<String, List<Map<String, dynamic>>> ridesByMonth = {};
      for (final ride in allRides) {
        final rideDate = _parseRideDate(ride);
        if (rideDate == null) continue;

        final isPastMonth = rideDate.year < current.year ||
            (rideDate.year == current.year && rideDate.month < current.month);
        if (!isPastMonth) continue;

        final monthKey =
            '${rideDate.year}-${rideDate.month.toString().padLeft(2, '0')}';
        ridesByMonth.putIfAbsent(monthKey, () => []).add(ride);
      }

      if (ridesByMonth.isEmpty) {
        await _saveLastCheckedMonth(current);
        return const MonthlyExportOutcome(
          exportedMonthLabels: [],
          exportedRideCount: 0,
          reportFiles: [],
        );
      }

      // Persist all ride distances into `mileage_data.json` BEFORE removing any files.
      await FuelService.instance.syncRideDistancesFromDisk();

      final sortedMonthKeys = ridesByMonth.keys.toList()..sort();
      final exportedLabels = <String>[];
      final reportFiles = <File>[];
      int exportedCount = 0;
      bool usedFallback = false;

      for (final monthKey in sortedMonthKeys) {
        final parts = monthKey.split('-');
        final year = int.parse(parts[0]);
        final month = int.parse(parts[1]);
        final monthRides = ridesByMonth[monthKey]!;

        final writeResult = await _exportMonthRides(
          year: year,
          month: month,
          monthRides: monthRides,
          exportedAt: current,
        );

        if (writeResult == null) continue;
        if (writeResult.usedFallback) usedFallback = true;

        // Verify written file before deleting rides from active app storage.
        if (await writeResult.file.exists() &&
            await writeResult.file.length() > 0) {
          for (final ride in monthRides) {
            await RideService.instance.deleteRideAndPhotos(
              ride,
              removeMileageRecord: false,
            );
          }
          exportedLabels.add(
            DateFormat('MMMM yyyy').format(DateTime(year, month)),
          );
          exportedCount += monthRides.length;
          reportFiles.add(writeResult.file);
        }
      }

      await FuelService.instance.calculateAllMileage();
      await _saveLastCheckedMonth(current);

      return MonthlyExportOutcome(
        exportedMonthLabels: exportedLabels,
        exportedRideCount: exportedCount,
        reportFiles: reportFiles,
        savedToFallbackDir: usedFallback,
      );
    } catch (e) {
      debugPrint('❌ Auto-export failed: $e');
      return const MonthlyExportOutcome(
        exportedMonthLabels: [],
        exportedRideCount: 0,
        reportFiles: [],
      );
    } finally {
      _isRunning = false;
      notifyListeners();
    }
  }

  /// Exports a specific month manually. When [removeFromApp] is true,
  /// removes exported rides and their photos after verifying the report file.
  Future<File?> exportMonthManually({
    required int year,
    required int month,
    bool removeFromApp = false,
  }) async {
    final allRides = await RideService.instance.loadAllRides(
      attachFilePath: true,
    );
    final monthRides = allRides.where((ride) {
      final dt = _parseRideDate(ride);
      return dt != null && dt.year == year && dt.month == month;
    }).toList();

    final monthFills = FuelService.instance.getFillsForMonth(year, month);
    if (monthRides.isEmpty && monthFills.isEmpty) {
      return null;
    }

    await FuelService.instance.syncRideDistancesFromDisk();

    final writeResult = await _exportMonthRides(
      year: year,
      month: month,
      monthRides: monthRides,
      exportedAt: DateTime.now(),
    );

    if (writeResult == null) return null;

    if (removeFromApp &&
        await writeResult.file.exists() &&
        await writeResult.file.length() > 0) {
      for (final ride in monthRides) {
        await RideService.instance.deleteRideAndPhotos(
          ride,
          removeMileageRecord: false,
        );
      }
      await FuelService.instance.calculateAllMileage();
    }

    notifyListeners();
    return writeResult.file;
  }

  Future<_WriteResult?> _exportMonthRides({
    required int year,
    required int month,
    required List<Map<String, dynamic>> monthRides,
    required DateTime exportedAt,
  }) async {
    final monthKey = '$year-${month.toString().padLeft(2, '0')}';
    final monthLabel = DateFormat('MMMM yyyy').format(DateTime(year, month));

    double totalDistanceMeters = 0.0;
    double topSpeed = 0.0;
    int totalDurationSeconds = 0;
    double totalElevationGain = 0.0;

    final cleanedRides = <Map<String, dynamic>>[];
    for (final ride in monthRides) {
      final copy = Map<String, dynamic>.from(ride)..remove('filePath');
      cleanedRides.add(copy);

      final dist =
          ((ride['distance'] ?? ride['totalDistance']) as num?)?.toDouble() ??
              0.0;
      totalDistanceMeters += dist;

      final speed = (ride['topSpeed'] as num?)?.toDouble() ?? 0.0;
      if (speed > topSpeed) topSpeed = speed;

      totalDurationSeconds += _parseDurationSeconds(ride['duration']);
      totalElevationGain +=
          (ride['elevationGain'] as num?)?.toDouble() ?? 0.0;
    }

    cleanedRides.sort((a, b) {
      final da = (a['date'] ?? a['startTime'] ?? '') as String;
      final db = (b['date'] ?? b['startTime'] ?? '') as String;
      return db.compareTo(da);
    });

    final monthFills = FuelService.instance.getFillsForMonth(year, month);
    final fuelSummary = FuelService.instance.getMonthlyFuelSummary(year, month);

    final reportPayload = jsonEncode({
      'formatVersion': 1,
      'reportType': 'monthly',
      'month': monthKey,
      'monthLabel': monthLabel,
      'exportedAt': exportedAt.toIso8601String(),
      'summary': {
        'rideCount': cleanedRides.length,
        'totalDistanceMeters':
            double.parse(totalDistanceMeters.toStringAsFixed(2)),
        'totalDistanceKm':
            double.parse((totalDistanceMeters / 1000).toStringAsFixed(2)),
        'topSpeedKmH': double.parse(topSpeed.toStringAsFixed(1)),
        'totalDurationSeconds': totalDurationSeconds,
        'totalElevationGainMeters':
            double.parse(totalElevationGain.toStringAsFixed(1)),
        ...fuelSummary,
      },
      'rides': cleanedRides,
      'fuel_fills': monthFills.map((f) => f.toJson()).toList(),
    });

    return _writeReportFile(monthKey: monthKey, content: reportPayload);
  }

  Future<_WriteResult?> _writeReportFile({
    required String monthKey,
    required String content,
  }) async {
    final primaryDir = await RideService.instance.resolveExportDirectory();
    if (primaryDir != null) {
      try {
        final file = await _uniqueReportFile(primaryDir, monthKey);
        await file.writeAsString(content);
        return _WriteResult(file: file, usedFallback: false);
      } catch (e) {
        debugPrint(
            '⚠️ Primary report export directory failed (${primaryDir.path}): $e');
      }
    }

    try {
      final fallbackDir = await _getFallbackReportsDir();
      final file = await _uniqueReportFile(fallbackDir, monthKey);
      await file.writeAsString(content);
      return _WriteResult(file: file, usedFallback: true);
    } catch (e) {
      debugPrint('❌ Fallback report export failed: $e');
      return null;
    }
  }

  Future<File> _uniqueReportFile(Directory dir, String monthKey) async {
    final baseFile =
        File('${dir.path}${Platform.pathSeparator}$_reportPrefix$monthKey.json');
    if (!await baseFile.exists()) return baseFile;
    final stamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
    return File(
      '${dir.path}${Platform.pathSeparator}$_reportPrefix${monthKey}_$stamp.json',
    );
  }

  Future<Directory> _getFallbackReportsDir() async {
    final appDir = await getApplicationDocumentsDirectory();
    final reportsDir =
        Directory('${appDir.path}${Platform.pathSeparator}monthly_reports');
    if (!await reportsDir.exists()) {
      await reportsDir.create(recursive: true);
    }
    return reportsDir;
  }

  /// Lists all saved monthly JSON reports across Downloads and fallback folder,
  /// sorted newest first.
  Future<List<File>> getAvailableReports() async {
    final seenPaths = <String>{};
    final reports = <File>[];

    Future<void> scanDir(Directory? dir) async {
      if (dir == null || !await dir.exists()) return;
      try {
        for (final entity in dir.listSync()) {
          if (entity is! File) continue;
          final name = entity.path.split(Platform.pathSeparator).last;
          if (name.startsWith(_reportPrefix) && name.endsWith('.json')) {
            if (seenPaths.add(entity.path)) {
              reports.add(entity);
            }
          }
        }
      } catch (e) {
        debugPrint('⚠️ Error scanning reports dir ${dir.path}: $e');
      }
    }

    await scanDir(await RideService.instance.resolveExportDirectory());
    await scanDir(await _getFallbackReportsDir());

    reports.sort((a, b) {
      try {
        return b.statSync().modified.compareTo(a.statSync().modified);
      } catch (_) {
        return b.path.compareTo(a.path);
      }
    });
    return reports;
  }

  /// Reads and decodes a monthly JSON report file.
  Future<Map<String, dynamic>?> readReport(File reportFile) async {
    try {
      final decoded = jsonDecode(await reportFile.readAsString());
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
    } catch (e) {
      debugPrint('❌ Error reading report ${reportFile.path}: $e');
    }
    return null;
  }

  /// Copies an externally picked JSON report into app `monthly_reports/` so it
  /// stays accessible across Android Scoped Storage restarts.
  Future<File?> importExternalReport(File sourceFile, String displayName) async {
    final data = await readReport(sourceFile);
    if (data == null || data['rides'] is! List) {
      return null;
    }

    final fallbackDir = await _getFallbackReportsDir();
    final safeName = displayName.startsWith(_reportPrefix)
        ? displayName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')
        : '$_reportPrefix${displayName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')}';
    final ensuredJson =
        safeName.endsWith('.json') ? safeName : '$safeName.json';
    var target =
        File('${fallbackDir.path}${Platform.pathSeparator}$ensuredJson');
    if (await target.exists()) {
      final stamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
      final stem = ensuredJson.substring(0, ensuredJson.length - 5);
      target = File(
        '${fallbackDir.path}${Platform.pathSeparator}${stem}_$stamp.json',
      );
    }

    await target.writeAsString(await sourceFile.readAsString());
    notifyListeners();
    return target;
  }

  /// Restores rides from a monthly JSON report back into active Ride Logs.
  Future<int> restoreReportRidesToApp(File reportFile) async {
    final data = await readReport(reportFile);
    if (data == null) return 0;

    final rides = data['rides'] as List<dynamic>? ?? [];
    final appDir = await getApplicationDocumentsDirectory();
    int restored = 0;

    for (final item in rides) {
      if (item is! Map) continue;
      final ride = Map<String, dynamic>.from(item);
      final dt = _parseRideDate(ride) ?? DateTime.now();
      final target = File(
        '${appDir.path}${Platform.pathSeparator}ride_${dt.millisecondsSinceEpoch}.json',
      );
      if (!await target.exists()) {
        await target.writeAsString(jsonEncode(ride));
        restored++;
      }
    }

    await FuelService.instance.syncRideDistancesFromDisk();
    await FuelService.instance.calculateAllMileage();
    return restored;
  }

  Future<bool> deleteReport(File reportFile) async {
    try {
      if (await reportFile.exists()) {
        await reportFile.delete();
      }
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('❌ Error deleting report: $e');
      return false;
    }
  }

  Future<void> _saveLastCheckedMonth(DateTime current) async {
    final prefs = await SharedPreferences.getInstance();
    final key =
        '${current.year}-${current.month.toString().padLeft(2, '0')}';
    await prefs.setString(_prefLastExportMonth, key);
  }

  static DateTime? _parseRideDate(Map<String, dynamic> ride) {
    final raw = (ride['date'] ?? ride['startTime']) as String?;
    return raw != null ? DateTime.tryParse(raw) : null;
  }

  static int _parseDurationSeconds(dynamic raw) {
    if (raw is! String) return 0;
    final parts = raw.split(':');
    if (parts.length != 3) return 0;
    final h = int.tryParse(parts[0]) ?? 0;
    final m = int.tryParse(parts[1]) ?? 0;
    final s = int.tryParse(parts[2]) ?? 0;
    return h * 3600 + m * 60 + s;
  }
}

class _WriteResult {
  final File file;
  final bool usedFallback;

  const _WriteResult({required this.file, required this.usedFallback});
}
