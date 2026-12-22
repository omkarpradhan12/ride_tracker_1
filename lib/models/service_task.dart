import 'package:flutter/material.dart';

enum ServiceStatus {
  unlogged,
  ok,
  dueSoon,
  overdue,
}

class ServiceLogEntry {
  final DateTime date;
  final double odometerKm;
  final String? note;

  const ServiceLogEntry({
    required this.date,
    required this.odometerKm,
    this.note,
  });

  factory ServiceLogEntry.fromJson(Map<String, dynamic> json) {
    return ServiceLogEntry(
      date: DateTime.tryParse(json['date'] as String? ?? '') ?? DateTime.now(),
      odometerKm: (json['odometerKm'] as num?)?.toDouble() ?? 0.0,
      note: json['note'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'date': date.toIso8601String(),
      'odometerKm': double.parse(odometerKm.toStringAsFixed(1)),
      if (note != null && note!.trim().isNotEmpty) 'note': note!.trim(),
    };
  }
}

class ServiceTask {
  final String id;
  final String name;
  final String iconKey;
  final int? intervalDays;
  final double? intervalKm;
  final DateTime? lastDoneDate;
  final double? lastDoneKm;
  final DateTime? snoozedUntil;
  final bool alertsMuted;
  final List<ServiceLogEntry> history;

  const ServiceTask({
    required this.id,
    required this.name,
    this.iconKey = 'wrench',
    this.intervalDays,
    this.intervalKm,
    this.lastDoneDate,
    this.lastDoneKm,
    this.snoozedUntil,
    this.alertsMuted = false,
    this.history = const [],
  });

  bool isSnoozed(DateTime now) {
    return snoozedUntil != null && now.isBefore(snoozedUntil!);
  }

  int? daysSinceLast(DateTime now) {
    if (lastDoneDate == null) return null;
    final diff = now.difference(lastDoneDate!).inDays;
    return diff < 0 ? 0 : diff;
  }

  double? kmSinceLast(double currentTotalKm) {
    if (lastDoneKm == null) return null;
    final diff = currentTotalKm - lastDoneKm!;
    return diff < 0 ? 0.0 : diff;
  }

  int? daysRemaining(DateTime now) {
    if (intervalDays == null || lastDoneDate == null) return null;
    return intervalDays! - daysSinceLast(now)!;
  }

  double? kmRemaining(double currentTotalKm) {
    if (intervalKm == null || lastDoneKm == null) return null;
    return intervalKm! - kmSinceLast(currentTotalKm)!;
  }

  double progressRatio(DateTime now, double currentTotalKm) {
    if (lastDoneDate == null) return 0.0;
    double maxRatio = 0.0;
    if (intervalDays != null && intervalDays! > 0) {
      final ratio = daysSinceLast(now)! / intervalDays!;
      if (ratio > maxRatio) maxRatio = ratio;
    }
    if (intervalKm != null && intervalKm! > 0 && lastDoneKm != null) {
      final ratio = kmSinceLast(currentTotalKm)! / intervalKm!;
      if (ratio > maxRatio) maxRatio = ratio;
    }
    return maxRatio.clamp(0.0, 1.5);
  }

  ServiceStatus statusFor(DateTime now, double currentTotalKm) {
    if (lastDoneDate == null) return ServiceStatus.unlogged;
    if (isSnoozed(now)) return ServiceStatus.ok;

    final dRem = daysRemaining(now);
    final kRem = kmRemaining(currentTotalKm);
    if ((dRem != null && dRem <= 0) || (kRem != null && kRem <= 0)) {
      return ServiceStatus.overdue;
    }
    if (progressRatio(now, currentTotalKm) >= 0.8) {
      return ServiceStatus.dueSoon;
    }
    return ServiceStatus.ok;
  }

  bool isAlertEligible(DateTime now, double currentTotalKm) {
    if (alertsMuted || isSnoozed(now)) return false;
    final st = statusFor(now, currentTotalKm);
    return st == ServiceStatus.dueSoon || st == ServiceStatus.overdue;
  }

  IconData get iconData {
    switch (iconKey) {
      case 'wash':
        return Icons.local_car_wash;
      case 'tire':
        return Icons.tire_repair;
      case 'chain':
        return Icons.link;
      case 'brake':
        return Icons.disc_full;
      case 'oil':
        return Icons.oil_barrel;
      default:
        return Icons.build_circle_outlined;
    }
  }

  ServiceTask copyWith({
    String? id,
    String? name,
    String? iconKey,
    int? intervalDays,
    bool clearIntervalDays = false,
    double? intervalKm,
    bool clearIntervalKm = false,
    DateTime? lastDoneDate,
    bool clearLastDoneDate = false,
    double? lastDoneKm,
    bool clearLastDoneKm = false,
    DateTime? snoozedUntil,
    bool clearSnoozedUntil = false,
    bool? alertsMuted,
    List<ServiceLogEntry>? history,
  }) {
    return ServiceTask(
      id: id ?? this.id,
      name: name ?? this.name,
      iconKey: iconKey ?? this.iconKey,
      intervalDays:
          clearIntervalDays ? null : (intervalDays ?? this.intervalDays),
      intervalKm: clearIntervalKm ? null : (intervalKm ?? this.intervalKm),
      lastDoneDate:
          clearLastDoneDate ? null : (lastDoneDate ?? this.lastDoneDate),
      lastDoneKm: clearLastDoneKm ? null : (lastDoneKm ?? this.lastDoneKm),
      snoozedUntil:
          clearSnoozedUntil ? null : (snoozedUntil ?? this.snoozedUntil),
      alertsMuted: alertsMuted ?? this.alertsMuted,
      history: history ?? this.history,
    );
  }

  factory ServiceTask.fromJson(Map<String, dynamic> json) {
    final rawHistory = json['history'];
    final historyList = <ServiceLogEntry>[];
    if (rawHistory is List) {
      for (final item in rawHistory) {
        if (item is Map) {
          historyList.add(
            ServiceLogEntry.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }

    return ServiceTask(
      id: json['id']?.toString() ??
          DateTime.now().microsecondsSinceEpoch.toString(),
      name: json['name']?.toString() ?? 'Service',
      iconKey: json['iconKey']?.toString() ?? 'wrench',
      intervalDays: (json['intervalDays'] as num?)?.toInt(),
      intervalKm: (json['intervalKm'] as num?)?.toDouble(),
      lastDoneDate: json['lastDoneDate'] != null
          ? DateTime.tryParse(json['lastDoneDate'].toString())
          : null,
      lastDoneKm: (json['lastDoneKm'] as num?)?.toDouble(),
      snoozedUntil: json['snoozedUntil'] != null
          ? DateTime.tryParse(json['snoozedUntil'].toString())
          : null,
      alertsMuted: (json['alertsMuted'] as bool?) ?? false,
      history: historyList,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'iconKey': iconKey,
      if (intervalDays != null) 'intervalDays': intervalDays,
      if (intervalKm != null) 'intervalKm': intervalKm,
      if (lastDoneDate != null) 'lastDoneDate': lastDoneDate!.toIso8601String(),
      if (lastDoneKm != null) 'lastDoneKm': lastDoneKm,
      if (snoozedUntil != null) 'snoozedUntil': snoozedUntil!.toIso8601String(),
      'alertsMuted': alertsMuted,
      'history': history.map((e) => e.toJson()).toList(),
    };
  }

  static List<ServiceTask> defaultPresets() {
    return [
      const ServiceTask(
        id: 'preset_wash',
        name: 'Bike Wash',
        iconKey: 'wash',
        intervalDays: 14,
      ),
      const ServiceTask(
        id: 'preset_tire',
        name: 'Tire Pressure',
        iconKey: 'tire',
        intervalDays: 14,
      ),
      const ServiceTask(
        id: 'preset_chain',
        name: 'Chain Clean & Lube',
        iconKey: 'chain',
        intervalDays: 21,
        intervalKm: 500,
      ),
      const ServiceTask(
        id: 'preset_brake',
        name: 'Brake Check',
        iconKey: 'brake',
        intervalDays: 90,
        intervalKm: 3000,
      ),
      const ServiceTask(
        id: 'preset_oil',
        name: 'Engine Oil Change',
        iconKey: 'oil',
        intervalDays: 180,
        intervalKm: 3000,
      ),
    ];
  }
}
