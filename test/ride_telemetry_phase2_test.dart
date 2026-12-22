import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ride_tracker_1/models/speed_settings.dart';
import 'package:ride_tracker_1/pages/history_page.dart';
import 'package:ride_tracker_1/services/settings_service.dart';
import 'package:ride_tracker_1/utils/ride_telemetry.dart';
import 'package:ride_tracker_1/widgets/ride_map_widgets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('StationaryAutoPauseTracker pauses after 10 min and resumes on movement',
      () {
    final tracker = StationaryAutoPauseTracker();
    final t0 = DateTime(2026, 12, 22, 9, 0, 0);
    tracker.start(t0);

    const p0 = LatLng(18.5204, 73.8567);
    final first = tracker.evaluatePosition(
      point: p0,
      speedKmH: 30.0,
      accuracyMeters: 5.0,
      distanceFromAnchorMeters: null,
      now: t0,
      isManuallyPaused: false,
    );
    expect(first.shouldRecordPoint, isTrue);
    expect(first.isMoving, isTrue);

    // GPS jitter (<20m, <4 km/h) at +5 minutes must NOT reset movement timer.
    final t5 = t0.add(const Duration(minutes: 5));
    final jitter = tracker.evaluatePosition(
      point: const LatLng(18.5205, 73.8568),
      speedKmH: 1.5,
      accuracyMeters: 8.0,
      distanceFromAnchorMeters: 12.0,
      now: t5,
      isManuallyPaused: false,
    );
    expect(jitter.isMoving, isFalse);
    expect(
      tracker.checkWatchdog(
        now: t5,
        isTracking: true,
        isManuallyPaused: false,
        autoPauseEnabled: true,
        autoPauseMinutes: 10,
      ),
      isFalse,
    );

    // At +10 minutes stationary, watchdog triggers auto-pause & trims idle tail.
    final t10 = t0.add(const Duration(minutes: 10));
    expect(
      tracker.checkWatchdog(
        now: t10,
        isTracking: true,
        isManuallyPaused: false,
        autoPauseEnabled: true,
        autoPauseMinutes: 10,
      ),
      isTrue,
    );
    expect(tracker.isAutoPaused, isTrue);
    expect(tracker.idleTrimDuration, const Duration(minutes: 10));

    // Jitter while auto-paused stays paused.
    final stillParked = tracker.evaluatePosition(
      point: const LatLng(18.52045, 73.85675),
      speedKmH: 2.0,
      accuracyMeters: 6.0,
      distanceFromAnchorMeters: 8.0,
      now: t10.add(const Duration(minutes: 2)),
      isManuallyPaused: false,
    );
    expect(stillParked.shouldRecordPoint, isFalse);
    expect(tracker.isAutoPaused, isTrue);

    // Manual pause never auto-resumes even at high speed.
    final manualGuard = tracker.evaluatePosition(
      point: const LatLng(18.5250, 73.8600),
      speedKmH: 45.0,
      accuracyMeters: 5.0,
      distanceFromAnchorMeters: 500.0,
      now: t10.add(const Duration(minutes: 3)),
      isManuallyPaused: true,
    );
    expect(manualGuard.didAutoResume, isFalse);
    expect(manualGuard.shouldRecordPoint, isFalse);

    // Riding again (>6 km/h) auto-resumes cleanly.
    final resume = tracker.evaluatePosition(
      point: const LatLng(18.5220, 73.8580),
      speedKmH: 24.0,
      accuracyMeters: 5.0,
      distanceFromAnchorMeters: 180.0,
      now: t10.add(const Duration(minutes: 4)),
      isManuallyPaused: false,
    );
    expect(resume.didAutoResume, isTrue);
    expect(resume.shouldRecordPoint, isTrue);
    expect(tracker.isAutoPaused, isFalse);
  });

  test('ElevationTracker smooths jitter and accumulates real climbs/descents',
      () {
    final elev = ElevationTracker(windowSize: 3, hysteresisMeters: 3.5);

    // Initial flat samples with +/-1m jitter should not add elevation gain.
    elev.recordSample(560.0, altitudeAccuracy: 5.0);
    elev.recordSample(561.0, altitudeAccuracy: 5.0);
    elev.recordSample(559.5, altitudeAccuracy: 5.0);
    expect(elev.elevationGain, 0.0);

    // Poor accuracy sample (>25m) is ignored.
    elev.recordSample(900.0, altitudeAccuracy: 40.0);
    expect(elev.maxElevation, lessThan(565.0));

    // Real climb of ~20m.
    elev.recordSample(570.0, altitudeAccuracy: 4.0);
    elev.recordSample(580.0, altitudeAccuracy: 4.0);
    elev.recordSample(585.0, altitudeAccuracy: 4.0);
    expect(elev.elevationGain, greaterThan(15.0));
    expect(elev.minElevation, 560.0);
    expect(elev.maxElevation, greaterThan(575.0));

    // Real descent.
    elev.recordSample(570.0, altitudeAccuracy: 4.0);
    elev.recordSample(565.0, altitudeAccuracy: 4.0);
    elev.recordSample(560.0, altitudeAccuracy: 4.0);
    expect(elev.elevationLoss, greaterThan(5.0));
  });

  test('RideMapWidgets batches consecutive same-color segments', () async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.instance.init();
    await SettingsService.instance.saveRanges([
      SpeedRange(threshold: 30.0, color: Colors.yellow),
      SpeedRange(threshold: 75.0, color: Colors.green),
      SpeedRange(threshold: 999.0, color: Colors.red),
    ]);

    final route = [
      const LatLng(18.50, 73.80),
      const LatLng(18.51, 73.81),
      const LatLng(18.52, 73.82),
      const LatLng(18.53, 73.83),
      const LatLng(18.54, 73.84),
    ];
    // 2 yellow segments, then 2 red (>75) segments -> should batch into
    // 1 black outline polyline + 2 color polylines = 3 total (not 6).
    final speeds = [20.0, 25.0, 80.0, 85.0];

    final polylines = RideMapWidgets.buildHeatmapPolylines(route, speeds);
    expect(polylines.length, 3);
    expect(polylines[0].color, Colors.black);
    expect(polylines[0].points.length, 3);
    expect(polylines[1].color, Colors.yellow);
    expect(polylines[1].points.length, 3);
    expect(polylines[2].color, Colors.red);
    expect(polylines[2].points.length, 3);
  });

  test('HistoryPageState.parseArchiveDisplayName preserves underscores', () {
    expect(
      HistoryPageState.parseArchiveDisplayName(
        'archive_konkan_ghat_ride_1700000000.json',
      ),
      'konkan_ghat_ride',
    );
  });
}
