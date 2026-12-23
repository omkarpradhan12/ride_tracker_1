import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ride_tracker_1/pages/fuel_dashboard.dart';
import 'package:ride_tracker_1/pages/garage_page.dart';
import 'package:ride_tracker_1/pages/history_page.dart';
import 'package:ride_tracker_1/services/fuel_service.dart';
import 'package:ride_tracker_1/services/monthly_report_service.dart';
import 'package:ride_tracker_1/services/ride_merge_service.dart';
import 'package:ride_tracker_1/services/ride_service.dart';
import 'package:ride_tracker_1/services/service_tracker_service.dart';
import 'package:ride_tracker_1/widgets/elevation_widgets.dart';

class _V303TestPathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  final String docsPath;
  final String downloadsPath;

  _V303TestPathProvider({required this.docsPath, required this.downloadsPath});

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
    tempRoot = Directory.systemTemp.createTempSync('swiftride_v303_');
    docsDir = Directory('${tempRoot.path}${Platform.pathSeparator}docs')
      ..createSync();
    downloadsDir = Directory('${tempRoot.path}${Platform.pathSeparator}dl')
      ..createSync();

    PathProviderPlatform.instance = _V303TestPathProvider(
      docsPath: docsDir.path,
      downloadsPath: downloadsDir.path,
    );
    SharedPreferences.setMockInitialValues({});
    await FuelService.instance.init();
    await ServiceTrackerService.instance.init();
  });

  tearDown(() {
    if (tempRoot.existsSync()) {
      tempRoot.deleteSync(recursive: true);
    }
  });

  test(
      'Manual fuel KM offset does not freeze subsequent rides & syncs Garage odometer',
      () async {
    // 100 km ride after fill
    File('${docsDir.path}${Platform.pathSeparator}ride_1700001000.json')
        .writeAsStringSync(jsonEncode({
      'date': '2026-12-10T10:00:00.000',
      'distance': 100000.0,
      'duration': '01:30:00',
      'route': [],
    }));

    final fillDate = DateTime(2026, 12, 9, 8, 0);
    await FuelService.instance.addFill(
      fillDate,
      4.0,
      costInr: 400.0,
      odometerKm: 12000.0,
    );
    await ServiceTrackerService.instance.syncFromFuelOdometer(12000.0, fillDate);

    // Initially Garage shows 12000 + 100 = 12100 km
    expect(ServiceTrackerService.instance.effectiveOdometerKm,
        closeTo(12100.0, 0.05));

    // User remembers a missed 12 km ride and edits KM since fill to 112 km (+12 delta).
    final id = FuelService.instance.latestFill!.id;
    await FuelService.instance.updateFillDistance(id, manualDistanceKm: 112.0);
    expect(FuelService.instance.latestDistanceSinceFillKm, closeTo(112.0, 0.01));

    // Record a subsequent 25 km ride -> fuel distance must advance to 137 km and
    // Garage odometer must advance to 12125 km automatically!
    final laterRide = {
      'date': '2026-12-11T09:00:00.000',
      'distance': 25000.0,
      'duration': '00:30:00',
      'route': [],
    };
    File('${docsDir.path}${Platform.pathSeparator}ride_1700001001.json')
        .writeAsStringSync(jsonEncode(laterRide));
    await FuelService.instance.recordRideDistance(laterRide);

    expect(FuelService.instance.latestDistanceSinceFillKm, closeTo(137.0, 0.01));
    expect(FuelService.instance.latestFill?.mileage, closeTo(137.0 / 4.0, 0.01));
    expect(ServiceTrackerService.instance.effectiveOdometerKm,
        closeTo(12125.0, 0.05));
  });

  testWidgets('GaragePage refreshes live when new ride updates FuelService',
      (WidgetTester tester) async {
    await tester.runAsync(
      () => ServiceTrackerService.instance.setCurrentOdometerKm(5000.0),
    );
    await tester.pumpWidget(const MaterialApp(home: GaragePage()));
    await tester.pumpAndSettle();

    expect(find.text('5000'), findsOneWidget);

    await tester.runAsync(() async {
      await FuelService.instance.recordRideDistance({
        'date': '2026-12-12T08:00:00.000',
        'distance': 42000.0,
      });
    });
    await tester.pumpAndSettle();

    expect(find.text('5042'), findsOneWidget);
  });

  test(
      'Monthly auto-export exports bundle runs & custom rides while preserving empty bundle shell',
      () async {
    final routeA = [
      [18.5200, 73.8500],
      [18.5350, 73.8650],
      [18.5500, 73.8800],
    ];
    final r1 = {
      'date': '2026-01-10T09:00:00.000',
      'startDate': '2026-01-10T08:40:00.000',
      'distance': 8000.0,
      'topSpeed': 60.0,
      'duration': '00:20:00',
      'route': routeA,
    };
    final r2 = {
      'date': '2026-01-12T09:02:00.000',
      'startDate': '2026-01-12T08:42:00.000',
      'distance': 8100.0,
      'topSpeed': 62.0,
      'duration': '00:20:00',
      'route': routeA,
    };
    final f1 = File('${docsDir.path}${Platform.pathSeparator}ride_1.json')
      ..writeAsStringSync(jsonEncode(r1));
    final f2 = File('${docsDir.path}${Platform.pathSeparator}ride_2.json')
      ..writeAsStringSync(jsonEncode(r2));
    await RideMergeService.instance.createCommuteStack(
      [
        {...r1, 'filePath': f1.path},
        {...r2, 'filePath': f2.path},
      ],
      name: 'Office Commute',
    );

    // Custom named ride from Jan 2026
    File('${docsDir.path}${Platform.pathSeparator}ride_3.json')
        .writeAsStringSync(jsonEncode({
      'name': 'Sunday Ghat Run',
      'date': '2026-01-18T11:00:00.000',
      'distance': 50000.0,
      'topSpeed': 90.0,
      'duration': '01:00:00',
      'route': [
        [18.70, 73.40],
        [18.75, 73.45],
      ],
    }));

    final outcome = await MonthlyReportService.instance.runAutoExportIfNeeded(
      now: DateTime(2026, 2, 2, 10, 0),
    );
    expect(outcome.didExport, isTrue);
    expect(outcome.exportedRideCount, 3);

    // Report file contains all 3 rides (custom named + 2 bundle runs tagged with bundleName)
    final reportData = jsonDecode(await outcome.reportFiles.first.readAsString())
        as Map<String, dynamic>;
    final exportedRides = reportData['rides'] as List;
    expect(exportedRides.length, 3);
    expect(
      exportedRides.any((r) => (r as Map)['name'] == 'Sunday Ghat Run'),
      isTrue,
    );
    expect(
      exportedRides
          .where((r) => (r as Map)['bundleName'] == 'Office Commute')
          .length,
      2,
    );

    // Standalone ride is deleted, while empty commute bundle shell remains on disk!
    expect(await RideService.instance.loadAllRides(), isEmpty);
    final stacks = await RideMergeService.instance.loadAllCommuteStacks();
    expect(stacks.length, 1);
    expect(stacks.first['name'], 'Office Commute');
    expect((stacks.first['runs'] as List), isEmpty);
    expect((stacks.first['anchorRoute'] as List).length, 3);

    // New matching Feb 2026 ride still matches the empty shell!
    final febRide = {
      'date': '2026-02-03T09:00:00.000',
      'startDate': '2026-02-03T08:40:00.000',
      'distance': 8050.0,
      'duration': '00:20:00',
      'route': routeA,
    };
    expect(RideMergeService.instance.ridesMatchStack(febRide, stacks.first),
        isTrue);
  });

  testWidgets(
      '3-month quarterly fuel auto-export preserves analytics KPIs and FuelDashboard charts',
      (WidgetTester tester) async {
    await tester.runAsync(() async {
      // Seed rides & fills across Q1 (Jan-Mar) and early Q2 (Apr)
      final rides = [
        {'date': '2026-01-15T10:00:00.000', 'distance': 160000.0},
        {'date': '2026-02-15T10:00:00.000', 'distance': 200000.0},
        {'date': '2026-03-15T10:00:00.000', 'distance': 180000.0},
        {'date': '2026-04-03T10:00:00.000', 'distance': 90000.0},
      ];
      for (int i = 0; i < rides.length; i++) {
        File('${docsDir.path}${Platform.pathSeparator}ride_q_$i.json')
            .writeAsStringSync(jsonEncode({...rides[i], 'route': []}));
        await FuelService.instance.recordRideDistance(rides[i]);
      }

      await FuelService.instance.addFill(
        DateTime(2026, 1, 5, 9),
        4.0,
        costInr: 400.0,
      );
      await FuelService.instance.addFill(
        DateTime(2026, 2, 5, 9),
        5.0,
        costInr: 525.0,
      );
      await FuelService.instance.addFill(
        DateTime(2026, 3, 5, 9),
        4.5,
        costInr: 472.5,
      );
      await FuelService.instance.addFill(
        DateTime(2026, 4, 1, 9),
        3.0,
        costInr: 315.0,
      );
    });

    final expectedAvgMileage = FuelService.instance.averageMileage;
    final expectedTotalFuel = FuelService.instance.totalFuel;
    final expectedTotalCost = FuelService.instance.totalCostInr;
    final expectedKmPerRupee = FuelService.instance.averageKmPerRupee;
    final expectedCostPerLiter = FuelService.instance.averageCostPerLiter;
    expect(FuelService.instance.fills.length, 4);

    await tester.runAsync(() async {
      final outcome = await MonthlyReportService.instance.runAutoExportIfNeeded(
        now: DateTime(2026, 4, 6, 10, 0),
      );
      expect(outcome.exportedFuelCount, 3);
      expect(outcome.exportedFuelQuarters, ['2026-Q1']);
      expect(
        outcome.reportFiles
            .any((f) => f.path.contains('swiftride_fuel_report_2026-Q1')),
        isTrue,
      );

      // Active UI refuels pruned down to latest quarter (Q2)
      expect(FuelService.instance.fills.length, 1);

      // Reload from disk and verify lifetime analytics remain 100% unchanged!
      await FuelService.instance.loadFills();
    });

    expect(FuelService.instance.averageMileage, closeTo(expectedAvgMileage, 0.01));
    expect(FuelService.instance.totalFuel, closeTo(expectedTotalFuel, 0.01));
    expect(FuelService.instance.totalCostInr, closeTo(expectedTotalCost, 0.01));
    expect(
        FuelService.instance.averageKmPerRupee, closeTo(expectedKmPerRupee, 0.001));
    expect(FuelService.instance.averageCostPerLiter,
        closeTo(expectedCostPerLiter, 0.01));
    expect(FuelService.instance.getCostTrendData().length, 4);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          backgroundColor: Colors.black,
          body: SingleChildScrollView(
            child: FuelDashboard(initiallyExpanded: true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('AVG MILEAGE'), findsOneWidget);
    expect(find.text('Mileage Trend (KM/L)'), findsOneWidget);
    expect(find.text('Petrol Rate Trend (₹/L)'), findsOneWidget);
    expect(find.text('Efficiency Trend (KM/₹)'), findsOneWidget);
  });

  testWidgets('HistoryPage multi-select drag handle drops selected rides onto bundle dock',
      (WidgetTester tester) async {
    await tester.runAsync(() async {
      final f1 = File('${docsDir.path}${Platform.pathSeparator}ride_b1.json')
        ..writeAsStringSync(jsonEncode({
          'date': '2026-12-10T09:00:00.000',
          'distance': 5000.0,
          'duration': '00:15:00',
          'route': [
            [18.52, 73.85],
            [18.54, 73.87],
          ],
        }));
      final f2 = File('${docsDir.path}${Platform.pathSeparator}ride_b2.json')
        ..writeAsStringSync(jsonEncode({
          'date': '2026-12-11T09:00:00.000',
          'distance': 5100.0,
          'duration': '00:15:00',
          'route': [
            [18.52, 73.85],
            [18.54, 73.87],
          ],
        }));
      await RideMergeService.instance.createCommuteStack(
        [
          {
            'date': '2026-12-10T09:00:00.000',
            'distance': 5000.0,
            'duration': '00:15:00',
            'route': [
              [18.52, 73.85],
              [18.54, 73.87],
            ],
            'filePath': f1.path,
          },
          {
            'date': '2026-12-11T09:00:00.000',
            'distance': 5100.0,
            'duration': '00:15:00',
            'route': [
              [18.52, 73.85],
              [18.54, 73.87],
            ],
            'filePath': f2.path,
          },
        ],
        name: 'Office Commute',
      );

      File('${docsDir.path}${Platform.pathSeparator}ride_s1.json')
          .writeAsStringSync(jsonEncode({
        'name': 'Solo Morning A',
        'date': '2026-12-20T09:00:00.000',
        'distance': 5050.0,
        'duration': '00:15:00',
        'route': [
          [18.52, 73.85],
          [18.54, 73.87],
        ],
      }));
      File('${docsDir.path}${Platform.pathSeparator}ride_s2.json')
          .writeAsStringSync(jsonEncode({
        'name': 'Solo Morning B',
        'date': '2026-12-21T09:00:00.000',
        'distance': 5080.0,
        'duration': '00:15:00',
        'route': [
          [18.52, 73.85],
          [18.54, 73.87],
        ],
      }));
    });

    await tester.pumpWidget(const MaterialApp(home: HistoryPage()));
    for (int i = 0; i < 30; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      if (find.text('SOLO MORNING A').evaluate().isNotEmpty) break;
    }
    await tester.pumpAndSettle();

    // Long press Solo Morning A to enter selection mode & select Solo Morning B too
    await tester.longPress(find.text('SOLO MORNING A'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SOLO MORNING B'));
    await tester.pumpAndSettle();

    expect(find.text('Office Commute (2)'), findsOneWidget);
    expect(find.text('New Bundle'), findsOneWidget);
    expect(find.byIcon(Icons.drag_indicator), findsWidgets);

    // Drag from the drag handle onto the "Office Commute (2)" DragTarget pill
    final handleCenter =
        tester.getCenter(find.byIcon(Icons.drag_indicator).first);
    final dockCenter = tester.getCenter(find.text('Office Commute (2)'));
    final gesture = await tester.startGesture(handleCenter);
    await tester.pump(const Duration(milliseconds: 60));
    await gesture.moveTo(dockCenter);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.runAsync(() => gesture.up());

    for (int i = 0; i < 30; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      if (find.text('4 RUNS').evaluate().isNotEmpty) break;
    }
    await tester.pumpAndSettle();

    expect(find.text('4 RUNS'), findsOneWidget);
  });

  testWidgets(
      'Route3DOrbitView shows tilted FlutterMap floor, clamps pitch below horizon, and resets cleanly',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 450,
            child: Route3DOrbitView(
              route: const [
                LatLng(18.450, 73.800),
                LatLng(18.460, 73.790),
                LatLng(18.470, 73.780),
              ],
              elevations: const [580.0, 820.0, 1080.0],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.text('Drag to orbit & tilt 3D terrain ribbon'), findsOneWidget);
    expect(find.text('Angle 35° • 1.0x'), findsOneWidget);

    // Drag upward strongly to tilt toward & slightly below horizon (never flips 260°).
    await tester.drag(find.byType(Route3DOrbitView), const Offset(120, -400));
    await tester.pumpAndSettle();
    expect(find.text('Angle -12° • 1.0x'), findsOneWidget);

    // Toggle minimal grid mode hides FlutterMap, toggling back restores it.
    await tester.tap(find.byIcon(Icons.grid_on));
    await tester.pumpAndSettle();
    expect(find.byType(FlutterMap), findsNothing);

    await tester.tap(find.byIcon(Icons.map));
    await tester.pumpAndSettle();
    expect(find.byType(FlutterMap), findsOneWidget);

    // Reset camera restores initial 35° angle.
    await tester.tap(find.byTooltip('Reset 3D camera'));
    await tester.pumpAndSettle();
    expect(find.text('Angle 35° • 1.0x'), findsOneWidget);
  });
}
