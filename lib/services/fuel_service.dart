import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '../models/fuel_fill.dart';

class FuelService extends ChangeNotifier {
  static final FuelService instance = FuelService._();
  FuelService._();

  static const String _fuelFileName = 'fuel_data.json';
  static const String _mileageFileName = 'mileage_data.json';

  List<FuelFill> _fills = [];
  List<FuelFill> get fills => List.unmodifiable(_fills);

  /// Exported prior-quarter fills retained in `mileage_data.json` so all
  /// lifetime KPIs and dashboard trend charts stay intact after 3-month export.
  List<FuelFill> _archivedFills = [];
  List<FuelFill> get archivedFills => List.unmodifiable(_archivedFills);

  List<FuelFill> get _allAnalyticsFills {
    final byId = <String, FuelFill>{};
    for (final f in _archivedFills) {
      byId[f.id] = f;
    }
    for (final f in _fills) {
      byId[f.id] = f;
    }
    return byId.values.toList()..sort((a, b) => a.date.compareTo(b.date));
  }

  /// Persistent ride distance ledger keyed by ``<isoDate>_<distanceMeters>``
  /// so mileage remains accurate even after monthly ride files are exported
  /// and removed from the app.
  final Map<String, Map<String, dynamic>> _rideDistances = {};

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  double get averageMileage {
    final validFills = _allAnalyticsFills
        .where((f) => f.mileage != null && f.mileage! > 0)
        .toList();
    if (validFills.isEmpty) return 0.0;
    return validFills.map((f) => f.mileage!).reduce((a, b) => a + b) /
        validFills.length;
  }

  double get totalFuel =>
      _allAnalyticsFills.fold(0.0, (sum, f) => sum + f.liters);

  double get totalCostInr =>
      _allAnalyticsFills.fold(0.0, (sum, f) => sum + f.costInr);

  double get averageCostPerLiter {
    if (_allAnalyticsFills.isEmpty || totalFuel <= 0) return 0.0;
    return totalCostInr / totalFuel;
  }

  /// Average km per rupee (fuel efficiency in distance per cost)
  double get averageKmPerRupee {
    final validFills = _allAnalyticsFills
        .where((f) => f.kmPerRupee != null && f.kmPerRupee! > 0)
        .toList();
    if (validFills.isEmpty) return 0.0;
    return validFills.map((f) => f.kmPerRupee!).reduce((a, b) => a + b) /
        validFills.length;
  }

  /// Average cost per 100 km
  double get averageCostPer100Km {
    final validFills = _allAnalyticsFills
        .where((f) => f.costPer100Km != null && f.costPer100Km! > 0)
        .toList();
    if (validFills.isEmpty) return 0.0;
    return validFills.map((f) => f.costPer100Km!).reduce((a, b) => a + b) /
        validFills.length;
  }

  FuelFill? get latestFill => _fills.isNotEmpty ? _fills.first : null;

  double get latestDistanceSinceFillKm =>
      latestFill?.distanceSinceFillKm ?? 0.0;

  double get totalTrackedRideKm =>
      _rideDistances.values.fold<double>(
        0.0,
        (sum, e) => sum + ((e['distance'] as num?)?.toDouble() ?? 0.0),
      ) /
      1000.0;

  /// Get last N fuel fills (sorted by date descending)
  List<FuelFill> getLastNFills(int n) {
    return _fills.take(n).toList();
  }

  /// Get cost & efficiency trend over time across active + exported fills.
  List<FuelFill> getCostTrendData() => _allAnalyticsFills;

  /// Returns fills belonging to a specific calendar month, sorted newest-first.
  List<FuelFill> getFillsForMonth(int year, int month) {
    return _allAnalyticsFills
        .where((f) => f.date.year == year && f.date.month == month)
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));
  }

  /// Returns a serializable fuel/mileage summary for a specific month.
  Map<String, dynamic> getMonthlyFuelSummary(int year, int month) {
    final monthFills = getFillsForMonth(year, month);
    final liters = monthFills.fold(0.0, (sum, f) => sum + f.liters);
    final cost = monthFills.fold(0.0, (sum, f) => sum + f.costInr);
    final validMileages = monthFills
        .where((f) => f.mileage != null && f.mileage! > 0)
        .map((f) => f.mileage!)
        .toList();
    final avgMonthMileage = validMileages.isEmpty
        ? 0.0
        : validMileages.reduce((a, b) => a + b) / validMileages.length;

    return {
      'fillCount': monthFills.length,
      'totalFuelLiters': double.parse(liters.toStringAsFixed(2)),
      'totalFuelCostInr': double.parse(cost.toStringAsFixed(2)),
      'averageMileageKmL': double.parse(avgMonthMileage.toStringAsFixed(2)),
    };
  }

  Future<void> init() async {
    await loadFills();
  }

  static String? _rideKey(Map<String, dynamic> ride) {
    final rawDate = (ride['date'] ?? ride['startTime']) as String?;
    final rawDist = (ride['distance'] ?? ride['totalDistance']) as num?;
    if (rawDate == null || rawDist == null) return null;
    if (DateTime.tryParse(rawDate) == null) return null;
    return '${rawDate}_${rawDist.toDouble().toStringAsFixed(3)}';
  }

  Future<void> loadFills() async {
    _isLoading = true;
    notifyListeners();
    try {
      final dir = await getApplicationDocumentsDirectory();
      final fuelFile =
          File('${dir.path}${Platform.pathSeparator}$_fuelFileName');
      if (await fuelFile.exists()) {
        final content = await fuelFile.readAsString();
        final List<dynamic> decoded = jsonDecode(content);
        _fills = decoded.map((item) => FuelFill.fromJson(item)).toList();
        _fills.sort((a, b) => b.date.compareTo(a.date));
      } else {
        _fills = [];
      }

      await _loadMileageLedger(dir);
      await _syncRideDistancesFromDisk(dir);
      await calculateAllMileage();
    } catch (e) {
      debugPrint('❌ Error loading fuel data: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> _loadMileageLedger(Directory dir) async {
    _rideDistances.clear();
    _archivedFills = [];
    final mileageFile =
        File('${dir.path}${Platform.pathSeparator}$_mileageFileName');
    if (!await mileageFile.exists()) return;
    try {
      final decoded = jsonDecode(await mileageFile.readAsString());
      if (decoded is Map<String, dynamic>) {
        final rawEntries = decoded['rideDistances'];
        if (rawEntries is List) {
          for (final entry in rawEntries) {
            if (entry is Map) {
              final map = Map<String, dynamic>.from(entry);
              final key = _rideKey(map);
              if (key != null) {
                _rideDistances[key] = {
                  'date': (map['date'] ?? map['startTime']) as String,
                  'distance':
                      ((map['distance'] ?? map['totalDistance']) as num)
                          .toDouble(),
                };
              }
            }
          }
        }
        final rawArchived = decoded['archivedFills'];
        if (rawArchived is List) {
          _archivedFills = rawArchived
              .whereType<Map>()
              .map((m) => FuelFill.fromJson(Map<String, dynamic>.from(m)))
              .toList();
        }
      }
    } catch (e) {
      debugPrint('⚠️ Error reading mileage ledger: $e');
    }
  }

  /// Archives completed quarterly fuel fills into `mileage_data.json` and
  /// prunes them from active `fuel_data.json` without losing analytics KPIs/charts.
  Future<void> archiveCompletedFills(List<FuelFill> fillsToArchive) async {
    if (fillsToArchive.isEmpty) return;
    final archiveIds = fillsToArchive.map((f) => f.id).toSet();
    final existingById = {for (final f in _archivedFills) f.id: f};
    for (final f in fillsToArchive) {
      existingById[f.id] = f;
    }
    _archivedFills = existingById.values.toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    _fills.removeWhere((f) => archiveIds.contains(f.id));
    await calculateAllMileage();
    await saveFills();
    notifyListeners();
  }

  Future<void> _saveMileageLedger() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final mileageFile =
          File('${dir.path}${Platform.pathSeparator}$_mileageFileName');

      final sortedDistances = _rideDistances.values.toList()
        ..sort((a, b) =>
            (a['date'] as String).compareTo(b['date'] as String));

      final payload = {
        'updatedAt': DateTime.now().toIso8601String(),
        'lifetime': {
          'averageMileageKmL':
              double.parse(averageMileage.toStringAsFixed(2)),
          'averageKmPerRupee':
              double.parse(averageKmPerRupee.toStringAsFixed(3)),
          'averageCostPer100Km':
              double.parse(averageCostPer100Km.toStringAsFixed(2)),
          'totalFuelLiters': double.parse(totalFuel.toStringAsFixed(2)),
          'totalCostInr': double.parse(totalCostInr.toStringAsFixed(2)),
          'fillCount': _allAnalyticsFills.length,
          'activeFillCount': _fills.length,
          'archivedFillCount': _archivedFills.length,
          'trackedRideCount': sortedDistances.length,
        },
        'archivedFills': _archivedFills.map((f) => f.toJson()).toList(),
        'fillsSummary': _fills.map((f) => f.toJson()).toList(),
        'rideDistances': sortedDistances,
      };

      await mileageFile.writeAsString(jsonEncode(payload));
    } catch (e) {
      debugPrint('❌ Error saving mileage ledger: $e');
    }
  }

  Future<void> saveFills() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}${Platform.pathSeparator}$_fuelFileName');
      final content = jsonEncode(_fills.map((f) => f.toJson()).toList());
      await file.writeAsString(content);
    } catch (e) {
      debugPrint('❌ Error saving fuel data: $e');
    }
  }

  Future<void> addFill(
    DateTime date,
    double liters, {
    double costInr = 0.0,
    double? manualDistanceKm,
    double? odometerKm,
  }) async {
    final newId = '${DateTime.now().microsecondsSinceEpoch}_${_fills.length}';
    final newFill = FuelFill(
      id: newId,
      date: date,
      liters: liters,
      costInr: costInr,
      odometerKm: odometerKm,
    );
    _fills.add(newFill);
    _fills.sort((a, b) => b.date.compareTo(a.date));
    if (manualDistanceKm != null) {
      final baseGpsKm = gpsDistanceKmForFill(newId);
      final idx = _fills.indexWhere((f) => f.id == newId);
      if (idx != -1) {
        _fills[idx] = _fills[idx].copyWith(
          manualDeltaKm: manualDistanceKm - baseGpsKm,
          clearManualDistance: true,
        );
      }
    }
    await calculateAllMileage();
    await saveFills();
    notifyListeners();
  }

  Future<void> deleteFill(String id) async {
    _fills.removeWhere((f) => f.id == id);
    await calculateAllMileage();
    await saveFills();
    notifyListeners();
  }

  Future<void> editFill(
    String id,
    DateTime date,
    double liters,
    double costInr, {
    double? manualDistanceKm,
    bool clearManualDistance = false,
    double? odometerKm,
    bool clearOdometer = false,
  }) async {
    final index = _fills.indexWhere((f) => f.id == id);
    if (index != -1) {
      _fills[index] = _fills[index].copyWith(
        date: date,
        liters: liters,
        costInr: costInr,
        clearManualDistance: true,
        clearManualDelta: clearManualDistance,
        odometerKm: odometerKm,
        clearOdometer: clearOdometer,
      );
      _fills.sort((a, b) => b.date.compareTo(a.date));
      if (!clearManualDistance && manualDistanceKm != null) {
        final baseGpsKm = gpsDistanceKmForFill(id);
        final updatedIdx = _fills.indexWhere((f) => f.id == id);
        if (updatedIdx != -1) {
          _fills[updatedIdx] = _fills[updatedIdx].copyWith(
            manualDeltaKm: manualDistanceKm - baseGpsKm,
            clearManualDistance: true,
          );
        }
      }
      await calculateAllMileage();
      await saveFills();
      notifyListeners();
    }
  }

  /// Updates only the distance/odometer adjustment for an existing fill.
  Future<void> updateFillDistance(
    String id, {
    double? manualDistanceKm,
    double? odometerKm,
    bool clearOdometer = false,
    bool resetToGps = false,
  }) async {
    final index = _fills.indexWhere((f) => f.id == id);
    if (index == -1) return;
    double? deltaKm;
    if (!resetToGps && manualDistanceKm != null) {
      final baseGpsKm = gpsDistanceKmForFill(id);
      deltaKm = manualDistanceKm - baseGpsKm;
    }
    _fills[index] = _fills[index].copyWith(
      clearManualDistance: resetToGps || manualDistanceKm != null,
      manualDeltaKm: resetToGps ? null : deltaKm,
      clearManualDelta: resetToGps,
      odometerKm: clearOdometer ? null : odometerKm,
      clearOdometer: clearOdometer,
    );
    await calculateAllMileage();
    await saveFills();
    notifyListeners();
  }

  /// Returns raw GPS-tracked distance (in km) recorded at or before [cutoff].
  double gpsDistanceKmUpTo(DateTime cutoff) {
    double totalMeters = 0.0;
    for (final ride in _rideDistances.values) {
      final rawDate = ride['date'] as String?;
      final rideDate = rawDate != null ? DateTime.tryParse(rawDate) : null;
      if (rideDate != null && !rideDate.isAfter(cutoff)) {
        totalMeters += (ride['distance'] as num).toDouble();
      }
    }
    return totalMeters / 1000.0;
  }

  /// Returns raw GPS-tracked distance (in km) for [fillId]'s period.
  double gpsDistanceKmForFill(String fillId) {
    final sortedFills = List<FuelFill>.from(_fills)
      ..sort((a, b) => a.date.compareTo(b.date));
    final idx = sortedFills.indexWhere((f) => f.id == fillId);
    if (idx == -1) return 0.0;
    final endDate =
        idx + 1 < sortedFills.length ? sortedFills[idx + 1].date : DateTime.now();
    return _gpsDistanceKmBetween(
      _rideDistances.values.toList(),
      sortedFills[idx].date,
      endDate,
    );
  }

  /// Registers a single ride into the persistent mileage ledger and updates
  /// mileage metrics. Call whenever a ride completes or is restored.
  Future<void> recordRideDistance(Map<String, dynamic> ride) async {
    final key = _rideKey(ride);
    if (key == null) return;
    _rideDistances[key] = {
      'date': (ride['date'] ?? ride['startTime']) as String,
      'distance':
          ((ride['distance'] ?? ride['totalDistance']) as num).toDouble(),
    };
    await calculateAllMileage();
    await saveFills();
  }

  /// Removes a ride from the persistent mileage ledger (for explicit user
  /// deletions — NOT used when exporting & clearing monthly rides).
  Future<void> removeRideFromMileageIndex(Map<String, dynamic> ride) async {
    final key = _rideKey(ride);
    if (key == null) return;
    _rideDistances.remove(key);
    await calculateAllMileage();
    await saveFills();
  }

  /// Scans active `ride_*.json` and `archive_*.json` files on disk and merges
  /// them into `_rideDistances` without discarding already-exported entries.
  Future<void> syncRideDistancesFromDisk() async {
    final dir = await getApplicationDocumentsDirectory();
    await _syncRideDistancesFromDisk(dir);
    await _saveMileageLedger();
  }

  Future<void> _syncRideDistancesFromDisk(Directory dir) async {
    try {
      final files =
          dir.listSync().whereType<File>().where((f) => f.path.endsWith('.json'));

      for (final f in files) {
        final name = f.path.split(Platform.pathSeparator).last;
        if (!name.startsWith('ride_') &&
            !name.startsWith('archive_') &&
            !name.startsWith('commute_')) {
          continue;
        }
        try {
          final data = jsonDecode(await f.readAsString());
          if (name.startsWith('archive_') && data is List) {
            for (final item in data) {
              if (item is Map<String, dynamic>) {
                _upsertRideEntry(item);
              } else if (item is Map) {
                _upsertRideEntry(Map<String, dynamic>.from(item));
              }
            }
          } else if (name.startsWith('commute_') &&
              data is Map &&
              data['runs'] is List) {
            for (final item in data['runs'] as List) {
              if (item is Map) {
                _upsertRideEntry(Map<String, dynamic>.from(item));
              }
            }
          } else if (name.startsWith('ride_') && data is Map) {
            _upsertRideEntry(Map<String, dynamic>.from(data));
          }
        } catch (e) {
          debugPrint('⚠️ Error reading ride file ${f.path}: $e');
        }
      }
    } catch (e) {
      debugPrint('❌ Error syncing ride distances: $e');
    }
  }

  void _upsertRideEntry(Map<String, dynamic> ride) {
    final key = _rideKey(ride);
    if (key == null) return;
    _rideDistances[key] = {
      'date': (ride['date'] ?? ride['startTime']) as String,
      'distance':
          ((ride['distance'] ?? ride['totalDistance']) as num).toDouble(),
    };
  }

  double _gpsDistanceKmBetween(
    List<Map<String, dynamic>> rides,
    DateTime start,
    DateTime end,
  ) {
    double totalDistanceMeters = 0.0;
    for (final ride in rides) {
      final rawDate = ride['date'] as String?;
      final rideDate = rawDate != null ? DateTime.tryParse(rawDate) : null;
      if (rideDate == null) continue;
      final includeRide =
          (rideDate.isAfter(start) || rideDate.isAtSameMomentAs(start)) &&
              (rideDate.isBefore(end) || rideDate.isAtSameMomentAs(end));
      if (includeRide) {
        totalDistanceMeters += (ride['distance'] as num).toDouble();
      }
    }
    return totalDistanceMeters / 1000.0;
  }

  Future<void> calculateAllMileage() async {
    if (_fills.isEmpty) {
      await _saveMileageLedger();
      notifyListeners();
      return;
    }

    // Ensure disk rides are merged in case rides were added/restored externally.
    final dir = await getApplicationDocumentsDirectory();
    await _syncRideDistancesFromDisk(dir);

    final rides = _rideDistances.values.toList();

    // Sort fills chronologically for calculation
    final sortedFills = List<FuelFill>.from(_fills)
      ..sort((a, b) => a.date.compareTo(b.date));
    final now = DateTime.now();
    bool migratedLegacyManual = false;

    for (int i = 0; i < sortedFills.length; i++) {
      var currentFill = sortedFills[i];
      final endDate = i + 1 < sortedFills.length ? sortedFills[i + 1].date : now;

      final gpsKm = _gpsDistanceKmBetween(rides, currentFill.date, endDate);

      double? odoDeltaKm;
      if (currentFill.odometerKm != null && i + 1 < sortedFills.length) {
        final nextOdo = sortedFills[i + 1].odometerKm;
        if (nextOdo != null && nextOdo >= currentFill.odometerKm!) {
          odoDeltaKm = nextOdo - currentFill.odometerKm!;
        }
      }

      // Migrate legacy fixed manualDistanceKm into a non-freezing GPS offset so
      // subsequent rides continue adding onto this fill until the next fill.
      if (currentFill.manualDeltaKm == null &&
          currentFill.manualDistanceKm != null &&
          odoDeltaKm == null) {
        final migrated = currentFill.copyWith(
          manualDeltaKm: currentFill.manualDistanceKm! - gpsKm,
          clearManualDistance: true,
        );
        final idx = _fills.indexWhere((f) => f.id == currentFill.id);
        if (idx != -1) _fills[idx] = migrated;
        currentFill = migrated;
        migratedLegacyManual = true;
      }

      final double? adjustedGpsKm = currentFill.manualDeltaKm != null
          ? (gpsKm + currentFill.manualDeltaKm!).clamp(0.0, double.infinity)
          : null;

      final effectiveDistanceKm = odoDeltaKm ?? adjustedGpsKm ?? gpsKm;

      currentFill.distanceSinceFillKm = effectiveDistanceKm;

      if (currentFill.liters > 0 && effectiveDistanceKm > 0) {
        currentFill.mileage = effectiveDistanceKm / currentFill.liters;
      } else {
        currentFill.mileage = null;
      }
    }

    if (migratedLegacyManual) {
      await saveFills();
    }
    await _saveMileageLedger();
    notifyListeners();
  }
}
