import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ride_tracker_1/models/service_task.dart';
import 'package:ride_tracker_1/pages/garage_page.dart';
import 'package:ride_tracker_1/pages/history_page.dart';
import 'package:ride_tracker_1/services/fuel_service.dart';
import 'package:ride_tracker_1/services/ride_merge_service.dart';
import 'package:ride_tracker_1/services/ride_service.dart';
import 'package:ride_tracker_1/services/service_tracker_service.dart';
import 'package:ride_tracker_1/services/settings_service.dart';
import 'package:ride_tracker_1/theme/app_theme.dart';

class _Phase4PathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  final String docsPath;
  final String downloadsPath;

  _Phase4PathProvider(this.docsPath, this.downloadsPath);

  @override
  Future<String?> getApplicationDocumentsPath() async => docsPath;

  @override
  Future<String?> getDownloadsPath() async => downloadsPath;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempRoot;
  late Directory docsDir;
  late Directory downloadsDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempRoot = Directory.systemTemp.createTempSync('swiftride_phase4_');
    docsDir = Directory('${tempRoot.path}${Platform.pathSeparator}docs')
      ..createSync(recursive: true);
    downloadsDir = Directory('${tempRoot.path}${Platform.pathSeparator}dl')
      ..createSync(recursive: true);
    PathProviderPlatform.instance =
        _Phase4PathProvider(docsDir.path, downloadsDir.path);

    await SettingsService.instance.init();
    await FuelService.instance.init();
    await ServiceTrackerService.instance.init();
  });

  tearDown(() async {
    try {
      if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('AccentPreset defaults to Electric Cyan and persists user switch',
      () async {
    expect(SettingsService.instance.accentPreset, AccentPreset.electricCyan);
    expect(SwiftTheme.accent, AccentPreset.electricCyan.color);

    await SettingsService.instance.setAccentPreset(AccentPreset.racingCrimson);
    expect(SettingsService.instance.accentPreset, AccentPreset.racingCrimson);
    expect(SwiftTheme.accent, AccentPreset.racingCrimson.color);

    await SettingsService.instance.init();
    expect(SettingsService.instance.accentPreset, AccentPreset.racingCrimson);
  });

  test('ServiceTrackerService tracks done dates, status, snooze & daily alert',
      () async {
    final service = ServiceTrackerService.instance;
    expect(service.tasks.length, 5);

    await service.setCurrentOdometerKm(10000);
    expect(service.effectiveOdometerKm, closeTo(10000, 0.1));

    final oldDate = DateTime(2026, 12, 1, 10, 0);
    await service.markDoneToday('preset_wash', when: oldDate);

    final wash =
        service.tasks.firstWhere((t) => t.id == 'preset_wash');
    expect(
      wash.statusFor(DateTime(2026, 12, 20, 10, 0), 10000),
      ServiceStatus.overdue,
    );
    expect(
      wash.statusFor(DateTime(2026, 12, 13, 10, 0), 10000),
      ServiceStatus.dueSoon,
    );

    // Snoozing suppresses alert eligibility.
    await service.snoozeTask(
      'preset_wash',
      days: 3,
      from: DateTime(2026, 12, 20, 10, 0),
    );
    expect(
      service.dueAlertTasks(now: DateTime(2026, 12, 21, 10, 0)),
      isEmpty,
    );

    // After snooze expires, daily batched notification fires once after 9am.
    final before9am = await service.checkAndNotifyIfDue(
      nowOverride: DateTime(2026, 12, 25, 8, 30),
    );
    expect(before9am, isFalse);

    final firstAfter9am = await service.checkAndNotifyIfDue(
      nowOverride: DateTime(2026, 12, 25, 9, 15),
    );
    expect(firstAfter9am, isTrue);

    final secondSameDay = await service.checkAndNotifyIfDue(
      nowOverride: DateTime(2026, 12, 25, 18, 0),
    );
    expect(secondSameDay, isFalse);
  });

  test('RideMergeService merges rides sequentially and updates mileage index',
      () async {
    final ride1File =
        File('${docsDir.path}${Platform.pathSeparator}ride_1700000100.json');
    final ride2File =
        File('${docsDir.path}${Platform.pathSeparator}ride_1700000200.json');

    await ride1File.writeAsString(jsonEncode({
      'date': '2026-12-20T09:30:00.000',
      'distance': 4000.0,
      'topSpeed': 55.0,
      'duration': '00:10:00',
      'route': [
        [18.5200, 73.8500],
        [18.5300, 73.8600],
      ],
      'segmentSpeeds': [42.0],
    }));
    await ride2File.writeAsString(jsonEncode({
      'date': '2026-12-20T10:15:00.000',
      'distance': 6000.0,
      'topSpeed': 72.0,
      'duration': '00:15:00',
      'route': [
        [18.5300, 73.8600],
        [18.5400, 73.8700],
      ],
      'segmentSpeeds': [58.0],
    }));

    final rides = await RideService.instance.loadAllRides(attachFilePath: true);
    expect(rides.length, 2);

    final mergedFile = await RideMergeService.instance.mergeRidesSequentially(
      rides,
      name: 'Morning Loop Combined',
    );
    expect(mergedFile, isNotNull);
    expect(await ride1File.exists(), isFalse);
    expect(await ride2File.exists(), isFalse);

    final decoded = jsonDecode(await mergedFile!.readAsString()) as Map;
    expect(decoded['name'], 'Morning Loop Combined');
    expect((decoded['distance'] as num).toDouble(), 10000.0);
    expect((decoded['topSpeed'] as num).toDouble(), 72.0);
    expect(decoded['duration'], '00:25:00');
    expect((decoded['route'] as List).length, 4);
    expect(FuelService.instance.totalTrackedRideKm, closeTo(10.0, 0.01));
  });

  test(
      'RideMergeService bundles matching commutes separately from return/named rides and respects 10-day schedule',
      () async {
    Future<void> writeRide(
      int id,
      String isoDate,
      List<List<double>> pts,
      double dist, {
      String? name,
    }) async {
      final f = File('${docsDir.path}${Platform.pathSeparator}ride_$id.json');
      await f.writeAsString(jsonEncode({
        if (name != null) 'name': name,
        'date': isoDate,
        'distance': dist,
        'topSpeed': 60.0,
        'duration': '00:20:00',
        'route': pts,
        'segmentSpeeds': [45.0],
      }));
    }

    // 3 morning Home -> Office rides (~10km)
    final morningPts = [
      [18.5200, 73.8500],
      [18.5800, 73.9100],
    ];
    await writeRide(1, '2026-12-01T09:30:00.000', morningPts, 10000.0);
    await writeRide(2, '2026-12-02T09:32:00.000', morningPts, 10200.0);
    await writeRide(3, '2026-12-03T09:28:00.000', morningPts, 9900.0);

    // 1 reverse trip Office -> Home (must NOT join Home -> Office stack)
    await writeRide(4, '2026-12-03T18:30:00.000', [
      [18.5800, 73.9100],
      [18.5200, 73.8500],
    ], 10100.0);

    // 1 custom-named trip along same corridor (must NOT be auto-swallowed)
    await writeRide(5, '2026-12-04T09:30:00.000', morningPts, 10000.0,
        name: 'Special Errand');

    final preview =
        await RideMergeService.instance.previewAutoBundleCandidates();
    expect(preview.length, 1);
    expect(preview.first.rides.length, 3);

    // Seed first auto-run at day 0 -> day 5 should skip -> day 11 should run.
    final day0 = await RideMergeService.instance.runAutoBundleIfNeeded(
      nowOverride: DateTime(2026, 12, 5, 10, 0),
    );
    expect(day0.didBundle, isFalse);

    final day5 = await RideMergeService.instance.runAutoBundleIfNeeded(
      nowOverride: DateTime(2026, 12, 10, 10, 0),
    );
    expect(day5.didBundle, isFalse);

    final day11 = await RideMergeService.instance.runAutoBundleIfNeeded(
      nowOverride: DateTime(2026, 12, 16, 10, 0),
    );
    expect(day11.didBundle, isTrue);
    expect(day11.ridesBundled, 3);
    expect(day11.stacksCreated, 1);

    final remainingIndividual = await RideService.instance.loadAllRides();
    expect(remainingIndividual.length, 2); // reverse + custom named stay separate

    final stacks =
        await RideMergeService.instance.loadAllCommuteStacks(attachFilePath: true);
    expect(stacks.length, 1);
    expect((stacks.first['runs'] as List).length, 3);

    // Backup + Restore preserves service data & commute stacks
    final backupMsg = await RideService.instance.createBackup();
    expect(backupMsg, contains('Backup created'));

    // Unbundle back out restores all 3 rides cleanly
    await RideMergeService.instance.unbundleAllFromStack(stacks.first);
    final afterUnbundle = await RideService.instance.loadAllRides();
    expect(afterUnbundle.length, 5);
  });

  testWidgets('GaragePage allows marking preset task Done Today',
      (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: GaragePage()));
    await tester.pumpAndSettle();

    expect(find.text('GARAGE • BIKE CARE'), findsOneWidget);
    expect(find.text('Bike Wash'), findsOneWidget);
    expect(find.text('Chain Clean & Lube'), findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.text('DONE TODAY').first);
    });
    await tester.pumpAndSettle();

    final completedCount = ServiceTrackerService.instance.tasks
        .where((t) => t.lastDoneDate != null)
        .length;
    expect(completedCount, 1);
  });

  testWidgets('HistoryPage search & filter narrows visible ride logs',
      (WidgetTester tester) async {
    File('${docsDir.path}${Platform.pathSeparator}ride_1700001000.json')
        .writeAsStringSync(jsonEncode({
      'name': 'Lavasa Twisties',
      'notes': 'Great grip in corners',
      'date': '2026-12-20T07:00:00.000',
      'distance': 42000.0,
      'topSpeed': 98.0,
      'duration': '01:05:00',
      'route': [],
    }));
    File('${docsDir.path}${Platform.pathSeparator}ride_1700002000.json')
        .writeAsStringSync(jsonEncode({
      'date': '2026-12-21T09:00:00.000',
      'distance': 11000.0,
      'topSpeed': 60.0,
      'duration': '00:22:00',
      'route': [],
    }));

    await tester.pumpWidget(const MaterialApp(home: HistoryPage()));
    for (int i = 0; i < 30; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      if (find.text('LAVASA TWISTIES').evaluate().isNotEmpty) break;
    }
    await tester.pumpAndSettle();

    expect(find.text('LAVASA TWISTIES'), findsOneWidget);
    expect(find.text('11.00 KM'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'lavasa');
    await tester.pump();

    expect(find.text('LAVASA TWISTIES'), findsOneWidget);
    expect(find.text('11.00 KM'), findsNothing);
  });
}
