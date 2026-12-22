import 'dart:collection';
import 'dart:math';

import 'package:latlong2/latlong.dart';

/// Smooths noisy GPS altitude samples with a sliding window and hysteresis
/// so minor elevation jitter does not inflate gain/loss totals.
class ElevationTracker {
  final int windowSize;
  final double hysteresisMeters;
  final double maxAccuracyMeters;

  final ListQueue<double> _window = ListQueue<double>();
  double? _lastCountedElevation;

  double? currentElevation;
  double elevationGain = 0.0;
  double elevationLoss = 0.0;
  double? minElevation;
  double? maxElevation;

  ElevationTracker({
    this.windowSize = 5,
    this.hysteresisMeters = 3.5,
    this.maxAccuracyMeters = 25.0,
  });

  void reset() {
    _window.clear();
    _lastCountedElevation = null;
    currentElevation = null;
    elevationGain = 0.0;
    elevationLoss = 0.0;
    minElevation = null;
    maxElevation = null;
  }

  /// Processes a raw GPS altitude reading and returns the smoothed altitude
  /// (rounded to 0.1 m), or falls back to [currentElevation] if accuracy is poor.
  double? recordSample(double rawAltitude, {double altitudeAccuracy = 0.0}) {
    if (!rawAltitude.isFinite) return currentElevation;
    // altitudeAccuracy == 0.0 occurs on devices/mocks that don't report vertical accuracy.
    if (altitudeAccuracy > maxAccuracyMeters) return currentElevation;

    _window.addLast(rawAltitude);
    if (_window.length > windowSize) {
      _window.removeFirst();
    }

    final smoothed =
        _window.reduce((a, b) => a + b) / _window.length;
    final rounded = double.parse(smoothed.toStringAsFixed(1));
    currentElevation = rounded;

    minElevation =
        minElevation == null ? rounded : min(minElevation!, rounded);
    maxElevation =
        maxElevation == null ? rounded : max(maxElevation!, rounded);

    if (_lastCountedElevation == null) {
      _lastCountedElevation = rounded;
    } else {
      final delta = rounded - _lastCountedElevation!;
      if (delta >= hysteresisMeters) {
        elevationGain += delta;
        _lastCountedElevation = rounded;
      } else if (delta <= -hysteresisMeters) {
        elevationLoss += -delta;
        _lastCountedElevation = rounded;
      }
    }

    return rounded;
  }
}

class PositionEvaluation {
  final bool shouldRecordPoint;
  final bool didAutoResume;
  final bool isMoving;

  const PositionEvaluation({
    required this.shouldRecordPoint,
    required this.didAutoResume,
    required this.isMoving,
  });
}

/// Manages stationary detection (20m anchor radius + speed checks) so rides
/// auto-pause after sustained inactivity and auto-resume once moving again.
class StationaryAutoPauseTracker {
  static const double stayRadiusMeters = 20.0;
  static const double resumeDistanceMeters = 25.0;
  static const double movingSpeedThresholdKmH = 4.0;
  static const double resumeSpeedThresholdKmH = 6.0;

  LatLng? anchorPoint;
  DateTime? lastMovementTime;
  bool isAutoPaused = false;
  Duration idleTrimDuration = Duration.zero;

  void start(DateTime now) {
    anchorPoint = null;
    lastMovementTime = now;
    isAutoPaused = false;
    idleTrimDuration = Duration.zero;
  }

  void reset() {
    anchorPoint = null;
    lastMovementTime = null;
    isAutoPaused = false;
    idleTrimDuration = Duration.zero;
  }

  PositionEvaluation evaluatePosition({
    required LatLng point,
    required double speedKmH,
    required double accuracyMeters,
    required double? distanceFromAnchorMeters,
    required DateTime now,
    required bool isManuallyPaused,
  }) {
    if (isManuallyPaused) {
      return const PositionEvaluation(
        shouldRecordPoint: false,
        didAutoResume: false,
        isMoving: false,
      );
    }

    if (anchorPoint == null) {
      anchorPoint = point;
      lastMovementTime = now;
      return const PositionEvaluation(
        shouldRecordPoint: true,
        didAutoResume: false,
        isMoving: true,
      );
    }

    final goodAccuracyForAnchor = accuracyMeters <= 20.0;
    final movedOutsideResumeRadius = goodAccuracyForAnchor &&
        (distanceFromAnchorMeters ?? 0.0) >= resumeDistanceMeters;
    final movedOutsideStayRadius = goodAccuracyForAnchor &&
        (distanceFromAnchorMeters ?? 0.0) >= stayRadiusMeters;

    if (isAutoPaused) {
      if (speedKmH >= resumeSpeedThresholdKmH || movedOutsideResumeRadius) {
        isAutoPaused = false;
        anchorPoint = point;
        lastMovementTime = now;
        return const PositionEvaluation(
          shouldRecordPoint: true,
          didAutoResume: true,
          isMoving: true,
        );
      }
      return const PositionEvaluation(
        shouldRecordPoint: false,
        didAutoResume: false,
        isMoving: false,
      );
    }

    final isMoving = speedKmH >= movingSpeedThresholdKmH || movedOutsideStayRadius;
    if (isMoving) {
      anchorPoint = point;
      lastMovementTime = now;
    }

    return PositionEvaluation(
      shouldRecordPoint: true,
      didAutoResume: false,
      isMoving: isMoving,
    );
  }

  /// Evaluates stationary duration on a periodic tick. Returns true if this
  /// call transitioned the tracker into auto-pause.
  bool checkWatchdog({
    required DateTime now,
    required bool isTracking,
    required bool isManuallyPaused,
    required bool autoPauseEnabled,
    required int autoPauseMinutes,
  }) {
    if (!isTracking ||
        isManuallyPaused ||
        isAutoPaused ||
        !autoPauseEnabled ||
        lastMovementTime == null) {
      return false;
    }

    final idle = now.difference(lastMovementTime!);
    if (idle >= Duration(minutes: autoPauseMinutes)) {
      isAutoPaused = true;
      idleTrimDuration += idle;
      return true;
    }
    return false;
  }
}

String formatRideDuration(Duration d) {
  String pad(int n) => n.toString().padLeft(2, '0');
  final safe = d.isNegative ? Duration.zero : d;
  return '${pad(safe.inHours)}:${pad(safe.inMinutes.remainder(60))}:${pad(safe.inSeconds.remainder(60))}';
}
