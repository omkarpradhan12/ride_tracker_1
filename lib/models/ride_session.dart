import '../utils/gpx_exporter.dart';

class RideSession {
  final DateTime startTime;
  DateTime? endTime;
  List<Map<String, double>> route = [];
  List<double> segmentSpeeds = [];
  double topSpeed = 0.0;
  double totalDistance = 0.0; // in meters

  RideSession({required this.startTime, List<double>? segmentSpeeds})
      : segmentSpeeds = segmentSpeeds ?? [];

  double get avgSpeed {
    if (endTime == null) return 0.0;
    final durationHours = endTime!.difference(startTime).inSeconds / 3600;
    return durationHours > 0 ? (totalDistance / 1000) / durationHours : 0.0;
  }

  bool get hasSegmentSpeeds => segmentSpeeds.isNotEmpty;

  factory RideSession.fromJson(Map<String, dynamic> json) {
    final rawStart = (json['startTime'] ?? json['date']) as String;
    final session = RideSession(
      startTime: DateTime.parse(rawStart),
      segmentSpeeds: json['segmentSpeeds'] != null
          ? List<double>.from(
              (json['segmentSpeeds'] as List).map((e) => (e as num).toDouble()))
          : [],
    );

    session.endTime = json['endTime'] != null
        ? DateTime.parse(json['endTime'] as String)
        : null;
    session.topSpeed = (json['topSpeed'] as num?)?.toDouble() ?? 0.0;
    session.totalDistance =
        ((json['totalDistance'] ?? json['distance']) as num?)?.toDouble() ?? 0.0;

    final parsed = RideExportHelper.parseRoutePoints(json['route']);
    session.route = parsed
        .map((p) => {'latitude': p.latitude, 'longitude': p.longitude})
        .toList();
    return session;
  }

  Map<String, dynamic> toJson() {
    final data = <String, dynamic>{
      'startTime': startTime.toIso8601String(),
      'endTime': endTime?.toIso8601String(),
      'topSpeed': topSpeed,
      'totalDistance': totalDistance,
      'route': route,
    };
    if (segmentSpeeds.isNotEmpty) {
      data['segmentSpeeds'] = segmentSpeeds;
    }
    return data;
  }
}
