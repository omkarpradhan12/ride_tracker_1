/// Data model for a geo-tagged photo captured during a ride.
class RidePhoto {
  final String filePath;
  final double latitude;
  final double longitude;
  final DateTime timestamp;

  RidePhoto({
    required this.filePath,
    required this.latitude,
    required this.longitude,
    required this.timestamp,
  });

  Map<String, dynamic> toJson() => {
        'filePath': filePath,
        'latitude': latitude,
        'longitude': longitude,
        'timestamp': timestamp.toIso8601String(),
      };

  factory RidePhoto.fromJson(Map<String, dynamic> json) => RidePhoto(
        filePath: json['filePath'] as String,
        latitude: (json['latitude'] as num).toDouble(),
        longitude: (json['longitude'] as num).toDouble(),
        timestamp: DateTime.parse(json['timestamp'] as String),
      );
}
