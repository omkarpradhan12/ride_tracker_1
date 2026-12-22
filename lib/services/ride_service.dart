import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'fuel_service.dart';
import 'service_tracker_service.dart';

class RideService extends ChangeNotifier {
  static final RideService instance = RideService._();
  RideService._();

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  String _lastBackupStatus = '';
  String get lastBackupStatus => _lastBackupStatus;

  static String _baseName(String path) =>
      path.split(Platform.pathSeparator).last;

  /// Get all individual ride files from app documents directory.
  Future<List<File>> getAllRideFiles() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      return dir
          .listSync()
          .whereType<File>()
          .where((f) {
            final name = _baseName(f.path);
            return name.startsWith('ride_') && name.endsWith('.json');
          })
          .toList();
    } catch (e) {
      debugPrint('❌ Error getting ride files: $e');
      return [];
    }
  }

  /// Get all archive files from app documents directory.
  Future<List<File>> getAllArchiveFiles() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      return dir
          .listSync()
          .whereType<File>()
          .where((f) {
            final name = _baseName(f.path);
            return name.startsWith('archive_') && name.endsWith('.json');
          })
          .toList();
    } catch (e) {
      debugPrint('❌ Error getting archive files: $e');
      return [];
    }
  }

  /// Load all rides and return as list of maps.
  Future<List<Map<String, dynamic>>> loadAllRides({
    bool attachFilePath = false,
  }) async {
    try {
      final files = await getAllRideFiles();
      final rides = <Map<String, dynamic>>[];

      for (final file in files) {
        try {
          final content = await file.readAsString();
          final decoded = jsonDecode(content);
          if (decoded is Map<String, dynamic>) {
            if (attachFilePath) decoded['filePath'] = file.path;
            rides.add(decoded);
          }
        } catch (e) {
          debugPrint('❌ Error reading ride file ${file.path}: $e');
        }
      }

      return rides;
    } catch (e) {
      debugPrint('❌ Error loading all rides: $e');
      return [];
    }
  }

  /// Delete a ride JSON file and any local photo files referenced by it.
  /// Set [removeMileageRecord] to false when deleting after monthly export so
  /// historical fuel mileage stays intact in `mileage_data.json`.
  Future<void> deleteRideAndPhotos(
    Map<String, dynamic> ride, {
    bool removeMileageRecord = true,
  }) async {
    final filePath = ride['filePath'] as String?;
    if (filePath != null) {
      final file = File(filePath);
      if (await file.exists()) {
        await file.delete();
      }
    }

    final photos = ride['photos'];
    if (photos is List) {
      for (final p in photos) {
        if (p is Map && p['filePath'] is String) {
          try {
            final photoFile = File(p['filePath'] as String);
            if (await photoFile.exists()) {
              await photoFile.delete();
            }
          } catch (e) {
            debugPrint('⚠️ Failed to delete ride photo: $e');
          }
        }
      }
    }

    if (removeMileageRecord) {
      await FuelService.instance.removeRideFromMileageIndex(ride);
    }
  }

  /// Resolves the shared Downloads directory (falling back to app documents).
  Future<Directory?> resolveExportDirectory() async {
    if (Platform.isAndroid) {
      final androidDownloads = Directory('/storage/emulated/0/Download');
      if (await androidDownloads.exists()) {
        return androidDownloads;
      }
    }
    try {
      final downloadsDir = await getDownloadsDirectory();
      if (downloadsDir != null && await downloadsDir.exists()) {
        return downloadsDir;
      }
    } catch (_) {}
    return getApplicationDocumentsDirectory();
  }

  /// Create a backup of rides, archives, fuel logs, and mileage ledger to Downloads (or app docs fallback).
  Future<String> createBackup() async {
    _isLoading = true;
    _lastBackupStatus = 'Creating backup...';
    notifyListeners();

    try {
      final rides = await loadAllRides();
      final archiveFiles = await getAllArchiveFiles();
      final archives = <String, dynamic>{};
      for (final f in archiveFiles) {
        try {
          archives[_baseName(f.path)] = jsonDecode(await f.readAsString());
        } catch (e) {
          debugPrint('⚠️ Skipping invalid archive in backup: ${f.path}: $e');
        }
      }

      final appDir = await getApplicationDocumentsDirectory();
      final fuelFile =
          File('${appDir.path}${Platform.pathSeparator}fuel_data.json');
      List<dynamic> fuelFills = [];
      if (await fuelFile.exists()) {
        try {
          final decodedFuel = jsonDecode(await fuelFile.readAsString());
          if (decodedFuel is List) fuelFills = decodedFuel;
        } catch (_) {}
      }

      final mileageFile =
          File('${appDir.path}${Platform.pathSeparator}mileage_data.json');
      Map<String, dynamic>? mileageData;
      if (await mileageFile.exists()) {
        try {
          final decodedMileage = jsonDecode(await mileageFile.readAsString());
          if (decodedMileage is Map<String, dynamic>) {
            mileageData = decodedMileage;
          }
        } catch (_) {}
      }

      final serviceFile =
          File('${appDir.path}${Platform.pathSeparator}service_data.json');
      Map<String, dynamic>? serviceData;
      if (await serviceFile.exists()) {
        try {
          final decodedService = jsonDecode(await serviceFile.readAsString());
          if (decodedService is Map<String, dynamic>) {
            serviceData = decodedService;
          }
        } catch (_) {}
      }

      final commuteFiles = appDir
          .listSync()
          .whereType<File>()
          .where((f) {
            final name = _baseName(f.path);
            return name.startsWith('commute_') && name.endsWith('.json');
          })
          .toList();
      final commuteStacks = <String, dynamic>{};
      for (final f in commuteFiles) {
        try {
          commuteStacks[_baseName(f.path)] = jsonDecode(await f.readAsString());
        } catch (_) {}
      }

      if (rides.isEmpty &&
          archives.isEmpty &&
          fuelFills.isEmpty &&
          mileageData == null &&
          serviceData == null &&
          commuteStacks.isEmpty) {
        _lastBackupStatus = 'No rides or fuel logs to backup';
        return _lastBackupStatus;
      }

      final backupDir = await resolveExportDirectory();
      if (backupDir == null || !await backupDir.exists()) {
        _lastBackupStatus = 'Backup folder not found';
        return _lastBackupStatus;
      }

      final timestamp = DateTime.now();
      final fileName =
          'ride_tracker_backup_${timestamp.year}${timestamp.month.toString().padLeft(2, '0')}${timestamp.day.toString().padLeft(2, '0')}_${timestamp.hour.toString().padLeft(2, '0')}${timestamp.minute.toString().padLeft(2, '0')}.json';
      final backupFile =
          File('${backupDir.path}${Platform.pathSeparator}$fileName');

      final backupData = jsonEncode({
        'backup_timestamp': timestamp.toIso8601String(),
        'ride_count': rides.length,
        'rides': rides,
        if (archives.isNotEmpty) 'archives': archives,
        if (fuelFills.isNotEmpty) 'fuel_fills': fuelFills,
        if (mileageData != null) 'mileage_data': mileageData,
        if (serviceData != null) 'service_data': serviceData,
        if (commuteStacks.isNotEmpty) 'commute_stacks': commuteStacks,
      });

      await backupFile.writeAsString(backupData);

      _lastBackupStatus =
          'Backup created: $fileName (${rides.length} rides, ${archives.length} archives)';
      debugPrint('✅ Backup created: ${backupFile.path}');
    } catch (e) {
      _lastBackupStatus = 'Backup failed: $e';
      debugPrint('❌ Backup error: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }

    return _lastBackupStatus;
  }

  /// Restore rides, archives, fuel logs, and mileage ledger from a backup file.
  Future<String> restoreFromBackup(File backupFile) async {
    _isLoading = true;
    _lastBackupStatus = 'Restoring backup...';
    notifyListeners();

    try {
      final content = await backupFile.readAsString();
      final backupData = jsonDecode(content) as Map<String, dynamic>;
      final appDir = await getApplicationDocumentsDirectory();

      final rides = backupData['rides'] as List<dynamic>? ?? [];
      final archives = backupData['archives'] as Map<String, dynamic>? ?? {};
      final fuelFills = backupData['fuel_fills'] as List<dynamic>? ?? [];
      final mileageData = backupData['mileage_data'] as Map<String, dynamic>?;
      final serviceData = backupData['service_data'] as Map<String, dynamic>?;
      final commuteStacks =
          backupData['commute_stacks'] as Map<String, dynamic>? ?? {};

      if (rides.isEmpty &&
          archives.isEmpty &&
          fuelFills.isEmpty &&
          mileageData == null &&
          serviceData == null &&
          commuteStacks.isEmpty) {
        _lastBackupStatus = 'No data found in backup file';
        return _lastBackupStatus;
      }

      int restoredCount = 0;
      for (final rideData in rides) {
        try {
          final ride = Map<String, dynamic>.from(rideData as Map);
          final rawDate = (ride['date'] ?? ride['startTime']) as String?;
          final timestamp = rawDate != null
              ? (DateTime.tryParse(rawDate) ?? DateTime.now())
              : DateTime.now();
          final fileName = 'ride_${timestamp.millisecondsSinceEpoch}.json';
          final rideFile =
              File('${appDir.path}${Platform.pathSeparator}$fileName');

          if (!await rideFile.exists()) {
            await rideFile.writeAsString(jsonEncode(ride));
            restoredCount++;
          }
        } catch (e) {
          debugPrint('❌ Error restoring individual ride: $e');
        }
      }

      int restoredArchives = 0;
      for (final entry in archives.entries) {
        final safeName = _baseName(entry.key);
        if (!safeName.startsWith('archive_') || !safeName.endsWith('.json')) {
          continue;
        }
        final target = File('${appDir.path}${Platform.pathSeparator}$safeName');
        if (!await target.exists()) {
          await target.writeAsString(jsonEncode(entry.value));
          restoredArchives++;
        }
      }

      int restoredFills = 0;
      if (fuelFills.isNotEmpty) {
        final fuelFile =
            File('${appDir.path}${Platform.pathSeparator}fuel_data.json');
        final List<Map<String, dynamic>> mergedFills = [];
        final existingIds = <String>{};

        if (await fuelFile.exists()) {
          try {
            final existing = jsonDecode(await fuelFile.readAsString());
            if (existing is List) {
              for (final item in existing) {
                if (item is Map) {
                  final map = Map<String, dynamic>.from(item);
                  final id = map['id']?.toString();
                  if (id != null) existingIds.add(id);
                  mergedFills.add(map);
                }
              }
            }
          } catch (_) {}
        }

        for (final item in fuelFills) {
          if (item is! Map) continue;
          final map = Map<String, dynamic>.from(item);
          final id = map['id']?.toString();
          if (id == null || !existingIds.contains(id)) {
            if (id != null) existingIds.add(id);
            mergedFills.add(map);
            restoredFills++;
          }
        }

        if (mergedFills.isNotEmpty) {
          await fuelFile.writeAsString(jsonEncode(mergedFills));
        }
      }

      if (mileageData != null) {
        final mileageFile =
            File('${appDir.path}${Platform.pathSeparator}mileage_data.json');
        if (!await mileageFile.exists()) {
          await mileageFile.writeAsString(jsonEncode(mileageData));
        } else {
          try {
            final existing = jsonDecode(await mileageFile.readAsString());
            if (existing is Map<String, dynamic>) {
              final existingDistances =
                  (existing['rideDistances'] as List?) ?? <dynamic>[];
              final incomingDistances =
                  (mileageData['rideDistances'] as List?) ?? <dynamic>[];
              final combined = <String, dynamic>{};
              for (final entry in [...existingDistances, ...incomingDistances]) {
                if (entry is Map) {
                  final d = entry['date']?.toString();
                  final dist = (entry['distance'] as num?)?.toDouble();
                  if (d != null && dist != null) {
                    combined['${d}_${dist.toStringAsFixed(3)}'] = {
                      'date': d,
                      'distance': dist,
                    };
                  }
                }
              }
              existing['rideDistances'] = combined.values.toList();
              await mileageFile.writeAsString(jsonEncode(existing));
            }
          } catch (_) {}
        }
      }

      for (final entry in commuteStacks.entries) {
        final safeName = _baseName(entry.key);
        if (!safeName.startsWith('commute_') || !safeName.endsWith('.json')) {
          continue;
        }
        final target = File('${appDir.path}${Platform.pathSeparator}$safeName');
        if (!await target.exists()) {
          await target.writeAsString(jsonEncode(entry.value));
        }
      }

      if (serviceData != null) {
        await ServiceTrackerService.instance.importFromMap(serviceData);
      }

      await FuelService.instance.loadFills();

      _lastBackupStatus =
          'Restored $restoredCount rides, $restoredArchives archives, and $restoredFills fuel fills';
      debugPrint('✅ Restoration complete: $_lastBackupStatus');
    } catch (e) {
      _lastBackupStatus = 'Restore failed: $e';
      debugPrint('❌ Restore error: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }

    return _lastBackupStatus;
  }

  /// List available backup files in Downloads (or fallback directory).
  Future<List<File>> getAvailableBackupFiles() async {
    try {
      final backupDir = await resolveExportDirectory();
      if (backupDir == null || !await backupDir.exists()) {
        return [];
      }

      final backupFiles = backupDir
          .listSync()
          .whereType<File>()
          .where((f) {
            final name = _baseName(f.path);
            return name.startsWith('ride_tracker_backup_') &&
                name.endsWith('.json');
          })
          .toList();

      backupFiles
          .sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));

      return backupFiles;
    } catch (e) {
      debugPrint('❌ Error listing backup files: $e');
      return [];
    }
  }

  /// Delete a backup file.
  Future<bool> deleteBackup(File backupFile) async {
    try {
      await backupFile.delete();
      debugPrint('✅ Backup deleted: ${backupFile.path}');
      return true;
    } catch (e) {
      debugPrint('❌ Error deleting backup: $e');
      return false;
    }
  }
}
