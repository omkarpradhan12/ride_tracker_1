import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/ride_photo.dart';
import '../services/fuel_service.dart';
import '../services/notification_service.dart';
import '../services/settings_service.dart';
import '../theme/app_theme.dart';
import '../utils/ride_telemetry.dart';
import '../widgets/ride_map_widgets.dart';

class GPSDashboard extends StatefulWidget {
  final ValueChanged<String>? onRideSaved;
  const GPSDashboard({super.key, this.onRideSaved});

  @override
  State<GPSDashboard> createState() => GPSDashboardState();
}

class GPSDashboardState extends State<GPSDashboard>
    with AutomaticKeepAliveClientMixin {
  bool isTracking = false;
  bool isManuallyPaused = false;
  bool isStopping = false;
  bool _followLocation = true;

  bool get isAutoPaused => _autoPauseTracker.isAutoPaused;
  bool get isPaused => isManuallyPaused || isAutoPaused;

  double currentSpeed = 0.0;
  double topSpeed = 0.0;
  double totalDistance = 0.0;

  final List<LatLng> _routePoints = [];
  final List<double> _routeSegmentSpeeds = [];
  final List<double> _elevations = [];
  final List<RidePhoto> _ridePhotos = [];

  final StationaryAutoPauseTracker _autoPauseTracker =
      StationaryAutoPauseTracker();
  final ElevationTracker _elevationTracker = ElevationTracker();

  StreamSubscription<Position>? _positionStream;
  final MapController _mapController = MapController();
  LatLng? _currentLocation;
  final LatLng _defaultLocation = const LatLng(18.5204, 73.8567);

  Stopwatch _stopwatch = Stopwatch();
  Timer? _uiTimer;
  String _elapsedTime = "00:00:00";
  DateTime? _rideStartTime;

  final ImagePicker _imagePicker = ImagePicker();

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _loadInitialLocation();
    final notif = RideNotificationService.instance;
    notif.onPauseTapped = () => _pauseRide();
    notif.onResumeTapped = () => _resumeRide();
    notif.onStopTapped = () => stopRide();
  }

  Future<void> _loadInitialLocation() async {
    try {
      final status = await Permission.locationWhenInUse.request();
      if (!status.isGranted) return;
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
      if (!mounted) return;
      setState(() {
        _currentLocation = LatLng(position.latitude, position.longitude);
      });
      _mapController.move(_currentLocation!, 16.0);
    } catch (e) {
      debugPrint("❌ Location Error: $e");
    }
  }

  Duration _movingDuration() {
    final moving = _stopwatch.elapsed - _autoPauseTracker.idleTrimDuration;
    return moving.isNegative ? Duration.zero : moving;
  }

  double get _avgSpeedKmH {
    final seconds = _movingDuration().inSeconds;
    if (seconds <= 0 || totalDistance <= 0) return 0.0;
    return (totalDistance / 1000.0) / (seconds / 3600.0);
  }

  void _onTimerTick(Timer _) {
    if (!mounted || !isTracking) return;

    final didAutoPause = _autoPauseTracker.checkWatchdog(
      now: DateTime.now(),
      isTracking: isTracking,
      isManuallyPaused: isManuallyPaused,
      autoPauseEnabled: SettingsService.instance.autoPauseEnabled,
      autoPauseMinutes: SettingsService.instance.autoPauseMinutes,
    );

    if (didAutoPause) {
      _stopwatch.stop();
      RideNotificationService.instance.showTracking(
        isPaused: true,
        isAutoPaused: true,
      );
      setState(() {
        currentSpeed = 0.0;
        _elapsedTime = formatRideDuration(_movingDuration());
      });
      debugPrint("⏸ Auto-paused after stationary timeout");
      return;
    }

    if (_stopwatch.isRunning) {
      setState(() => _elapsedTime = formatRideDuration(_movingDuration()));
    }
  }

  void _onPositionUpdate(Position pos) {
    if (!mounted) return;
    if (pos.accuracy > 25) return;

    final now = DateTime.now();
    final newPoint = LatLng(pos.latitude, pos.longitude);
    final speedKmH = pos.speed > 0 ? pos.speed * 3.6 : 0.0;

    final anchor = _autoPauseTracker.anchorPoint;
    final distanceFromAnchor = anchor != null
        ? Geolocator.distanceBetween(
            anchor.latitude,
            anchor.longitude,
            pos.latitude,
            pos.longitude,
          )
        : null;

    final eval = _autoPauseTracker.evaluatePosition(
      point: newPoint,
      speedKmH: speedKmH,
      accuracyMeters: pos.accuracy,
      distanceFromAnchorMeters: distanceFromAnchor,
      now: now,
      isManuallyPaused: isManuallyPaused,
    );

    if (!eval.shouldRecordPoint) return;

    if (eval.didAutoResume) {
      _stopwatch.start();
      RideNotificationService.instance.showTracking(isPaused: false);
      debugPrint("▶️ Auto-resumed on movement");
    }

    setState(() {
      currentSpeed = eval.isMoving ? speedKmH : 0.0;
      if (speedKmH > topSpeed) topSpeed = speedKmH;

      final smoothedAlt = _elevationTracker.recordSample(
        pos.altitude,
        altitudeAccuracy: pos.altitudeAccuracy,
      );

      if (_routePoints.isNotEmpty) {
        final distanceDelta = Geolocator.distanceBetween(
          _routePoints.last.latitude,
          _routePoints.last.longitude,
          pos.latitude,
          pos.longitude,
        );
        if (distanceDelta > 2.0 && (eval.isMoving || speedKmH >= 3.0)) {
          totalDistance += distanceDelta;
          _routePoints.add(newPoint);
          _routeSegmentSpeeds.add(speedKmH);
          if (smoothedAlt != null) {
            _elevations.add(smoothedAlt);
          }
        }
      } else {
        _routePoints.add(newPoint);
        if (smoothedAlt != null) {
          _elevations.add(smoothedAlt);
        }
      }
      _currentLocation = newPoint;
    });

    if (_followLocation) {
      final currentZoom = _mapController.camera.zoom;
      _mapController.move(
        newPoint,
        currentZoom > 3 ? currentZoom : 16.0,
      );
    }
  }

  Future<void> startRide() async {
    if (isTracking) return;

    final status = await Permission.location.request();
    if (!status.isGranted) {
      debugPrint("⚠️ Permission Denied");
      return;
    }

    setState(() {
      isTracking = true;
      isManuallyPaused = false;
      _followLocation = true;
      _routePoints.clear();
      _routeSegmentSpeeds.clear();
      _elevations.clear();
      _ridePhotos.clear();
      _elevationTracker.reset();
      _autoPauseTracker.start(DateTime.now());
      _rideStartTime = DateTime.now();
      currentSpeed = 0.0;
      totalDistance = 0.0;
      topSpeed = 0.0;
      _elapsedTime = "00:00:00";
      _stopwatch = Stopwatch()
        ..reset()
        ..start();
      _uiTimer?.cancel();
      _uiTimer = Timer.periodic(const Duration(seconds: 1), _onTimerTick);
    });

    final LocationSettings locationSettings =
        (defaultTargetPlatform == TargetPlatform.android)
            ? AndroidSettings(
                accuracy: LocationAccuracy.best,
                distanceFilter: 3,
                intervalDuration: const Duration(seconds: 2),
                foregroundNotificationConfig:
                    const ForegroundNotificationConfig(
                  notificationText: "Location in use by SwiftRide",
                  notificationTitle: "SwiftRide",
                  enableWakeLock: true,
                  notificationChannelName: 'SwiftRide Location',
                ),
              )
            : const LocationSettings(
                accuracy: LocationAccuracy.best,
                distanceFilter: 3,
              );

    _positionStream =
        Geolocator.getPositionStream(locationSettings: locationSettings)
            .listen(_onPositionUpdate);

    await RideNotificationService.instance.showTracking(isPaused: false);
    debugPrint("🛰️ Tracking Started");
  }

  Future<void> stopRide() async {
    if (!isTracking || isStopping) return;

    if (mounted) {
      setState(() => isStopping = true);
    }

    final subscription = _positionStream;
    _positionStream = null;
    try {
      await subscription?.cancel();
    } catch (e) {
      debugPrint('❌ Position stream cancel failed: $e');
    }

    _stopwatch.stop();
    _uiTimer?.cancel();

    try {
      await RideNotificationService.instance.dismiss();
    } catch (e) {
      debugPrint('❌ Notification dismiss failed: $e');
    }

    String? savedPath;
    try {
      savedPath = await _saveRide();
    } catch (e) {
      debugPrint('❌ Save ride failed: $e');
    }

    _autoPauseTracker.reset();

    if (mounted) {
      setState(() {
        isTracking = false;
        isManuallyPaused = false;
        isStopping = false;
        currentSpeed = 0.0;
      });
      if (savedPath != null) {
        widget.onRideSaved?.call(savedPath);
      }
    }

    debugPrint("🛑 Tracking Stopped");
  }

  void _pauseRide() {
    if (!isTracking || isManuallyPaused) return;
    _stopwatch.stop();
    setState(() {
      isManuallyPaused = true;
      currentSpeed = 0.0;
    });
    RideNotificationService.instance.showTracking(isPaused: true);
    debugPrint("⏸ Manually paused");
  }

  void _resumeRide() {
    if (!isTracking || (!isManuallyPaused && !isAutoPaused)) return;
    _autoPauseTracker.isAutoPaused = false;
    _autoPauseTracker.lastMovementTime = DateTime.now();
    _stopwatch.start();
    setState(() => isManuallyPaused = false);
    RideNotificationService.instance.showTracking(isPaused: false);
    debugPrint("▶️ Ride resumed");
  }

  Future<void> _capturePhoto() async {
    if (!isTracking || _currentLocation == null) return;
    try {
      final XFile? photo = await _imagePicker.pickImage(
        source: ImageSource.camera,
        imageQuality: 85,
      );
      if (photo == null) return;

      final dir = await getApplicationDocumentsDirectory();
      final fileName = 'photo_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final savedPath = '${dir.path}/$fileName';
      await File(photo.path).copy(savedPath);

      final ridePhoto = RidePhoto(
        filePath: savedPath,
        latitude: _currentLocation!.latitude,
        longitude: _currentLocation!.longitude,
        timestamp: DateTime.now(),
      );

      setState(() => _ridePhotos.add(ridePhoto));
      debugPrint("📸 Photo saved: $fileName at $_currentLocation");
    } catch (e) {
      debugPrint("❌ Photo capture error: $e");
    }
  }

  Future<String?> _saveRide() async {
    if (_routePoints.isEmpty) return null;
    try {
      final dir = await getApplicationDocumentsDirectory();
      final now = DateTime.now();
      final fileName = 'ride_${now.millisecondsSinceEpoch}.json';
      final file = File('${dir.path}/$fileName');

      final movingDurationStr = formatRideDuration(_movingDuration());
      final totalElapsedStr = formatRideDuration(_stopwatch.elapsed);

      final rideMap = <String, dynamic>{
        'date': now.toIso8601String(),
        if (_rideStartTime != null) 'startDate': _rideStartTime!.toIso8601String(),
        'distance': totalDistance,
        'topSpeed': topSpeed,
        'avgSpeed': double.parse(_avgSpeedKmH.toStringAsFixed(1)),
        'duration': movingDurationStr,
        'totalElapsedDuration': totalElapsedStr,
        'route': _routePoints.map((p) => [p.latitude, p.longitude]).toList(),
        'segmentSpeeds': _routeSegmentSpeeds,
        if (_elevations.isNotEmpty) 'elevations': _elevations,
        if (_elevationTracker.minElevation != null) ...{
          'elevationGain':
              double.parse(_elevationTracker.elevationGain.toStringAsFixed(1)),
          'elevationLoss':
              double.parse(_elevationTracker.elevationLoss.toStringAsFixed(1)),
          'minElevation': _elevationTracker.minElevation,
          'maxElevation': _elevationTracker.maxElevation,
        },
        'photos': _ridePhotos.map((p) => p.toJson()).toList(),
      };

      await file.writeAsString(jsonEncode(rideMap));
      await FuelService.instance.recordRideDistance(rideMap);
      debugPrint("💾 Ride saved: $fileName");
      return file.path;
    } catch (e) {
      debugPrint("❌ Save error: $e");
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListenableBuilder(
      listenable: SettingsService.instance,
      builder: (context, _) => Column(
        children: [
          _buildStatPanel(),
          Expanded(child: _buildMap()),
          _buildActionRow(),
        ],
      ),
    );
  }

  Widget _buildMap() {
    return ListenableBuilder(
      listenable: SettingsService.instance,
      builder: (context, _) {
        final mapStyle = SettingsService.instance.mapLayerStyle;
        return Stack(
          children: [
            FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: _currentLocation ?? _defaultLocation,
                initialZoom: 15.0,
                onPositionChanged: (_, hasGesture) {
                  if (hasGesture && _followLocation) {
                    setState(() => _followLocation = false);
                  }
                },
              ),
              children: [
                RideMapWidgets.osmTileLayer(style: mapStyle),
                if (_currentLocation != null)
                  MarkerLayer(
                    markers: [
                      if (_routePoints.isNotEmpty)
                        Marker(
                          point: _routePoints.first,
                          width: 30,
                          height: 30,
                          child: RideMapWidgets.circleIcon(
                            Colors.green,
                            Icons.play_arrow,
                          ),
                        ),
                      if (_routePoints.isNotEmpty && !isTracking)
                        Marker(
                          point: _routePoints.last,
                          width: 30,
                          height: 30,
                          child: RideMapWidgets.circleIcon(
                            Colors.red,
                            Icons.stop,
                          ),
                        ),
                      ..._ridePhotos.map(
                        (p) => Marker(
                          point: LatLng(p.latitude, p.longitude),
                          width: 54,
                          height: 64,
                          child: RideMapWidgets.photoMarker(p),
                        ),
                      ),
                      Marker(
                        point: _currentLocation!,
                        width: 18,
                        height: 18,
                        child: Container(
                          decoration: BoxDecoration(
                            color: isPaused
                                ? Colors.blueAccent
                                : SwiftTheme.accent,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                        ),
                      ),
                    ],
                  ),
                PolylineLayer(
                  polylines: RideMapWidgets.buildHeatmapPolylines(
                    _routePoints,
                    _routeSegmentSpeeds,
                  ),
                ),
              ],
            ),
            Positioned(
              top: 12,
              left: 12,
              child: RideMapWidgets.mapLayerPill(
                currentStyle: mapStyle,
                onSelected: (s) =>
                    SettingsService.instance.setMapLayerStyle(s),
              ),
            ),
            if (isTracking)
              Positioned(
                top: 12,
                right: 12,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: SwiftTheme.surface.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: SwiftTheme.borderAccent),
                  ),
                  child: Text(
                    "${currentSpeed.toStringAsFixed(1)} km/h",
                    style: SwiftTheme.tabular(
                      const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ),
            if (_currentLocation != null)
              Positioned(
                right: 14,
                bottom: 14,
                child: FloatingActionButton.small(
                  heroTag: 'recenter_map_btn',
                  backgroundColor: _followLocation
                      ? SwiftTheme.accent
                      : SwiftTheme.surfaceElevated,
                  onPressed: () {
                    setState(() => _followLocation = true);
                    if (_currentLocation != null) {
                      _mapController.move(_currentLocation!, 16.0);
                    }
                  },
                  child: Icon(
                    _followLocation ? Icons.my_location : Icons.gps_not_fixed,
                    color: _followLocation ? Colors.black : SwiftTheme.accent,
                    size: 20,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildStatPanel() {
    final elev = _elevationTracker.currentElevation;

    return Container(
      padding: const EdgeInsets.only(top: 52, bottom: 14),
      decoration: const BoxDecoration(
        color: SwiftTheme.surface,
        border: Border(bottom: BorderSide(color: SwiftTheme.borderSubtle)),
      ),
      child: Column(
        children: [
          if (isPaused)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(vertical: 6),
              color: (isAutoPaused ? Colors.amber : Colors.blueAccent)
                  .withValues(alpha: 0.2),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    isAutoPaused
                        ? Icons.pause_circle_outline
                        : Icons.pause_circle_filled,
                    color: isAutoPaused ? Colors.amber : Colors.blueAccent,
                    size: 16,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    isAutoPaused
                        ? "AUTO-PAUSED (STATIONARY)"
                        : "RIDE PAUSED",
                    style: TextStyle(
                      color: isAutoPaused ? Colors.amber : Colors.blueAccent,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.5,
                    ),
                  ),
                ],
              ),
            ),
          Row(
            children: [
              _statHeader(
                "DISTANCE",
                (totalDistance / 1000).toStringAsFixed(2),
                "KM",
              ),
              _statHeader("TIME", _elapsedTime, "HRS"),
              _statHeader(
                "TOP SPEED",
                topSpeed.toStringAsFixed(1),
                "KM/H",
              ),
            ],
          ),
          if (isTracking) ...[
            const SizedBox(height: 10),
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 12),
              decoration: SwiftTheme.cardDecoration(
                color: SwiftTheme.surfaceCard,
                radius: 12,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _secondaryStat(
                    "AVG",
                    "${_avgSpeedKmH.toStringAsFixed(1)} km/h",
                  ),
                  _secondaryStat(
                    "ALT",
                    elev != null ? "${elev.toStringAsFixed(0)} m" : "—",
                  ),
                  _secondaryStat(
                    "CLIMB",
                    "+${_elevationTracker.elevationGain.toStringAsFixed(0)} m",
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: _buildSpeedLegend(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _secondaryStat(String label, String value) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          "$label ",
          style: const TextStyle(
            color: SwiftTheme.textSubtle,
            fontSize: 10,
            letterSpacing: 0.8,
          ),
        ),
        Text(
          value,
          style: SwiftTheme.tabular(
            const TextStyle(
              color: Colors.white70,
              fontSize: 12,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSpeedLegend() {
    return ListenableBuilder(
      listenable: SettingsService.instance,
      builder: (context, _) {
        final ranges = SettingsService.instance.ranges;
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: ranges.asMap().entries.map((entry) {
            final i = entry.key;
            final r = entry.value;
            String label;
            if (i == 0) {
              label = "0–${r.threshold.toInt()}";
            } else if (i == ranges.length - 1) {
              label = "${ranges[i - 1].threshold.toInt()}+";
            } else {
              label =
                  "${ranges[i - 1].threshold.toInt() + 1}–${r.threshold.toInt()}";
            }
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                children: [
                  Container(
                    width: 12,
                    height: 4,
                    decoration: BoxDecoration(
                      color: r.color,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    label,
                    style: const TextStyle(color: Colors.white38, fontSize: 9),
                  ),
                ],
              ),
            );
          }).toList(),
        );
      },
    );
  }

  Widget _buildActionRow() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      decoration: const BoxDecoration(
        color: SwiftTheme.surface,
        border: Border(top: BorderSide(color: SwiftTheme.borderSubtle)),
      ),
      child: !isTracking
          ? ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: SwiftTheme.accent,
                minimumSize: const Size(double.infinity, 62),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              onPressed: startRide,
              icon: const Icon(Icons.play_arrow, color: Colors.black),
              label: const Text(
                "START NEW RIDE",
                style: TextStyle(
                  color: Colors.black,
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.6,
                ),
              ),
            )
          : Row(
              children: [
                _iconActionButton(
                  icon: Icons.photo_camera,
                  color: Colors.deepPurpleAccent,
                  onPressed: isStopping ? null : _capturePhoto,
                  tooltip: "Photo",
                  badge:
                      _ridePhotos.isNotEmpty ? "${_ridePhotos.length}" : null,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: isPaused
                          ? Colors.blueAccent
                          : SwiftTheme.surfaceElevated,
                      minimumSize: const Size(0, 62),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      side: BorderSide(
                        color: isPaused
                            ? Colors.blueAccent
                            : SwiftTheme.borderSubtle,
                      ),
                    ),
                    onPressed: isStopping
                        ? null
                        : isPaused
                            ? _resumeRide
                            : _pauseRide,
                    icon: Icon(
                      isPaused ? Icons.play_arrow : Icons.pause,
                      color: Colors.white,
                    ),
                    label: Text(
                      isPaused ? "RESUME" : "PAUSE",
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: SwiftTheme.danger,
                      minimumSize: const Size(0, 62),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: isStopping ? null : stopRide,
                    icon: isStopping
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.stop, color: Colors.white),
                    label: Text(
                      isStopping ? "STOPPING..." : "FINISH",
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _iconActionButton({
    required IconData icon,
    required Color color,
    VoidCallback? onPressed,
    required String tooltip,
    String? badge,
  }) {
    return SizedBox(
      width: 62,
      height: 62,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: color.withValues(alpha: 0.2),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: color.withValues(alpha: 0.6)),
              ),
              padding: EdgeInsets.zero,
            ),
            onPressed: onPressed,
            child: Icon(icon, color: color, size: 26),
          ),
          if (badge != null)
            Positioned(
              right: -4,
              top: -4,
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: SwiftTheme.accent,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  badge,
                  style: const TextStyle(
                    fontSize: 9,
                    color: Colors.black,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _statHeader(String label, String val, String unit) => Expanded(
        child: Column(
          children: [
            Text(
              label,
              style: const TextStyle(
                color: SwiftTheme.textMuted,
                fontSize: 10,
                letterSpacing: 1.4,
              ),
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  val,
                  style: SwiftTheme.tabular(
                    const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  unit,
                  style: TextStyle(
                    color: SwiftTheme.accent,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ],
        ),
      );

  @override
  void dispose() {
    _uiTimer?.cancel();
    _positionStream?.cancel();
    final notif = RideNotificationService.instance;
    notif.onPauseTapped = null;
    notif.onResumeTapped = null;
    notif.onStopTapped = null;
    super.dispose();
  }
}
