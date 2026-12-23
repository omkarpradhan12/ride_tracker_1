class FuelFill {
  final String id;
  final DateTime date;
  final double liters;
  final double costInr;
  final double? manualDistanceKm;
  final double? manualDeltaKm;
  final double? odometerKm;
  double? mileage; // Calculated mileage for this fill (km/L)
  double? distanceSinceFillKm; // Effective distance recorded from this fill until next fill or now

  FuelFill({
    required this.id,
    required this.date,
    required this.liters,
    required this.costInr,
    this.manualDistanceKm,
    this.manualDeltaKm,
    this.odometerKm,
    this.mileage,
    this.distanceSinceFillKm,
  });

  bool get isDistanceManuallyAdjusted =>
      manualDeltaKm != null || manualDistanceKm != null;
  bool get hasOdometer => odometerKm != null;

  /// Calculate rupees per liter
  double get costPerLiter => liters > 0 ? costInr / liters : 0.0;

  /// Calculate km per rupee (efficiency metric)
  double? get kmPerRupee =>
      (mileage != null && costPerLiter > 0) ? mileage! / costPerLiter : null;

  /// Get fuel cost per 100 km
  double? get costPer100Km =>
      (mileage != null && mileage! > 0) ? (100 / mileage!) * costPerLiter : null;

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date.toIso8601String(),
        'liters': liters,
        'costInr': costInr,
        if (manualDistanceKm != null) 'manualDistanceKm': manualDistanceKm,
        if (manualDeltaKm != null) 'manualDeltaKm': manualDeltaKm,
        if (odometerKm != null) 'odometerKm': odometerKm,
        'mileage': mileage,
        'distanceSinceFillKm': distanceSinceFillKm,
      };

  factory FuelFill.fromJson(Map<String, dynamic> json) => FuelFill(
        id: json['id'] as String,
        date: DateTime.parse(json['date'] as String),
        liters: (json['liters'] as num).toDouble(),
        costInr: (json['costInr'] as num?)?.toDouble() ?? 0.0,
        manualDistanceKm: (json['manualDistanceKm'] as num?)?.toDouble(),
        manualDeltaKm: (json['manualDeltaKm'] as num?)?.toDouble(),
        odometerKm: (json['odometerKm'] as num?)?.toDouble(),
        mileage: (json['mileage'] as num?)?.toDouble(),
        distanceSinceFillKm: (json['distanceSinceFillKm'] as num?)?.toDouble(),
      );

  FuelFill copyWith({
    String? id,
    DateTime? date,
    double? liters,
    double? costInr,
    double? manualDistanceKm,
    bool clearManualDistance = false,
    double? manualDeltaKm,
    bool clearManualDelta = false,
    double? odometerKm,
    bool clearOdometer = false,
    double? mileage,
    double? distanceSinceFillKm,
  }) {
    return FuelFill(
      id: id ?? this.id,
      date: date ?? this.date,
      liters: liters ?? this.liters,
      costInr: costInr ?? this.costInr,
      manualDistanceKm: clearManualDistance
          ? null
          : (manualDistanceKm ?? this.manualDistanceKm),
      manualDeltaKm:
          clearManualDelta ? null : (manualDeltaKm ?? this.manualDeltaKm),
      odometerKm: clearOdometer ? null : (odometerKm ?? this.odometerKm),
      mileage: mileage ?? this.mileage,
      distanceSinceFillKm: distanceSinceFillKm ?? this.distanceSinceFillKm,
    );
  }
}
