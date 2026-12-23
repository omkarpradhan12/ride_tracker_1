import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/service_task.dart';
import 'fuel_service.dart';
import 'notification_service.dart';

class ServiceTrackerService extends ChangeNotifier {
  static final ServiceTrackerService instance = ServiceTrackerService._();
  ServiceTrackerService._();

  static const String _fileName = 'service_data.json';
  static const String _keyLastNotifDate = 'last_service_notif_date';

  List<ServiceTask> _tasks = [];
  double _baseOdometerKm = 0.0;
  bool _isLoading = false;
  bool _initialized = false;

  List<ServiceTask> get tasks => List.unmodifiable(_tasks);
  double get baseOdometerKm => _baseOdometerKm;
  bool get isLoading => _isLoading;
  bool get isInitialized => _initialized;

  /// Total bike odometer estimated from calibrated baseline + persistent
  /// tracked GPS ride distances in [FuelService].
  double get effectiveOdometerKm {
    final total = _baseOdometerKm + FuelService.instance.totalTrackedRideKm;
    return total < 0 ? 0.0 : total;
  }

  Future<void> init() async {
    await load();
  }

  Future<void> load() async {
    _isLoading = true;
    notifyListeners();
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}${Platform.pathSeparator}$_fileName');
      if (await file.exists()) {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map<String, dynamic>) {
          _baseOdometerKm =
              (decoded['baseOdometerKm'] as num?)?.toDouble() ?? 0.0;
          final rawTasks = decoded['tasks'] as List<dynamic>? ?? [];
          _tasks = rawTasks
              .whereType<Map>()
              .map((m) => ServiceTask.fromJson(Map<String, dynamic>.from(m)))
              .toList();
        } else {
          _tasks = List<ServiceTask>.from(ServiceTask.defaultPresets());
        }
      } else {
        _tasks = List<ServiceTask>.from(ServiceTask.defaultPresets());
        await _save();
      }
    } catch (e) {
      debugPrint('❌ Error loading service tracker: $e');
      if (_tasks.isEmpty) {
        _tasks = List<ServiceTask>.from(ServiceTask.defaultPresets());
      }
    } finally {
      _initialized = true;
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> _save() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}${Platform.pathSeparator}$_fileName');
      await file.writeAsString(jsonEncode(toExportMap()));
    } catch (e) {
      debugPrint('❌ Error saving service tracker: $e');
    }
  }

  Map<String, dynamic> toExportMap() {
    return {
      'baseOdometerKm': double.parse(_baseOdometerKm.toStringAsFixed(1)),
      'tasks': _tasks.map((t) => t.toJson()).toList(),
    };
  }

  Future<void> importFromMap(Map<String, dynamic> data) async {
    final baseOdo = (data['baseOdometerKm'] as num?)?.toDouble();
    if (baseOdo != null && _baseOdometerKm == 0.0) {
      _baseOdometerKm = baseOdo;
    }
    final rawTasks = data['tasks'] as List<dynamic>? ?? [];
    final existingById = {for (final t in _tasks) t.id: t};
    for (final raw in rawTasks) {
      if (raw is! Map) continue;
      final incoming = ServiceTask.fromJson(Map<String, dynamic>.from(raw));
      final current = existingById[incoming.id];
      if (current == null ||
          (incoming.lastDoneDate != null &&
              (current.lastDoneDate == null ||
                  incoming.lastDoneDate!.isAfter(current.lastDoneDate!)))) {
        existingById[incoming.id] = incoming;
      }
    }
    _tasks = existingById.values.toList();
    await _save();
    notifyListeners();
  }

  /// Calibrates the bike odometer offset so [effectiveOdometerKm] matches [odoKm].
  Future<void> setCurrentOdometerKm(double odoKm) async {
    final tracked = FuelService.instance.totalTrackedRideKm;
    _baseOdometerKm = odoKm - tracked;
    await _save();
    notifyListeners();
  }

  /// Syncs the Garage odometer baseline from a Petrol entry's [odoKm] at
  /// [fillDate] so tracked rides after that fill continue adding cleanly.
  Future<void> syncFromFuelOdometer(double odoKm, DateTime fillDate) async {
    if (!_initialized) return;
    final trackedUpToFill = FuelService.instance.gpsDistanceKmUpTo(fillDate);
    _baseOdometerKm = odoKm - trackedUpToFill;
    await _save();
    notifyListeners();
  }

  Future<void> markDoneToday(
    String taskId, {
    DateTime? when,
    double? odometerOverrideKm,
    String? note,
  }) async {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx == -1) return;

    final now = when ?? DateTime.now();
    final odoKm = odometerOverrideKm ?? effectiveOdometerKm;
    final entry = ServiceLogEntry(
      date: now,
      odometerKm: odoKm,
      note: note,
    );

    final task = _tasks[idx];
    final updatedHistory = [entry, ...task.history];
    _tasks[idx] = task.copyWith(
      lastDoneDate: now,
      lastDoneKm: odoKm,
      clearSnoozedUntil: true,
      history: updatedHistory,
    );
    await _save();
    notifyListeners();
  }

  Future<void> addTask({
    required String name,
    String iconKey = 'wrench',
    int? intervalDays,
    double? intervalKm,
  }) async {
    final task = ServiceTask(
      id: 'custom_${DateTime.now().microsecondsSinceEpoch}',
      name: name.trim(),
      iconKey: iconKey,
      intervalDays: intervalDays,
      intervalKm: intervalKm,
    );
    _tasks.add(task);
    await _save();
    notifyListeners();
  }

  Future<void> updateTask(ServiceTask updated) async {
    final idx = _tasks.indexWhere((t) => t.id == updated.id);
    if (idx == -1) return;
    _tasks[idx] = updated;
    await _save();
    notifyListeners();
  }

  Future<void> deleteTask(String taskId) async {
    _tasks.removeWhere((t) => t.id == taskId);
    await _save();
    notifyListeners();
  }

  Future<void> snoozeTask(String taskId, {int days = 3, DateTime? from}) async {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx == -1) return;
    final base = from ?? DateTime.now();
    _tasks[idx] = _tasks[idx].copyWith(
      snoozedUntil: base.add(Duration(days: days)),
    );
    await _save();
    notifyListeners();
  }

  Future<void> toggleMute(String taskId) async {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx == -1) return;
    _tasks[idx] = _tasks[idx].copyWith(
      alertsMuted: !_tasks[idx].alertsMuted,
    );
    await _save();
    notifyListeners();
  }

  /// Counts eligible due/overdue tasks at [now].
  List<ServiceTask> dueAlertTasks({DateTime? now}) {
    final ref = now ?? DateTime.now();
    final odo = effectiveOdometerKm;
    return _tasks.where((t) => t.isAlertEligible(ref, odo)).toList();
  }

  /// Sends at most ONE batched daily summary notification (from 9:00 AM onward)
  /// when one or more unmuted/unsnoozed tasks are due soon or overdue.
  Future<bool> checkAndNotifyIfDue({DateTime? nowOverride}) async {
    final now = nowOverride ?? DateTime.now();
    if (now.hour < 9) return false;

    final due = dueAlertTasks(now: now);
    if (due.isEmpty) return false;

    final prefs = await SharedPreferences.getInstance();
    final todayKey = DateFormat('yyyy-MM-dd').format(now);
    if (prefs.getString(_keyLastNotifDate) == todayKey) {
      return false;
    }

    final names = due.take(3).map((t) => t.name).join(', ');
    final extra = due.length > 3 ? ' +${due.length - 3} more' : '';
    final odo = effectiveOdometerKm;
    final overdueCount =
        due.where((t) => t.statusFor(now, odo) == ServiceStatus.overdue).length;
    final prefix = overdueCount > 0 ? '$overdueCount overdue' : '${due.length} due soon';

    await RideNotificationService.instance.showServiceReminder(
      title: 'Bike Care Reminder ($prefix)',
      body: '$names$extra',
    );
    await prefs.setString(_keyLastNotifDate, todayKey);
    return true;
  }
}
