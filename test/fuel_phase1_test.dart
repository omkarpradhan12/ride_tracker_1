import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ride_tracker_1/pages/fuel_dashboard.dart';
import 'package:ride_tracker_1/pages/fuel_page.dart';
import 'package:ride_tracker_1/services/fuel_service.dart';

class _TestPathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  final String docsPath;
  final String downloadsPath;

  _TestPathProvider({required this.docsPath, required this.downloadsPath});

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
    tempRoot = Directory.systemTemp.createTempSync('swiftride_phase1_');
    docsDir = Directory('${tempRoot.path}${Platform.pathSeparator}docs')
      ..createSync();
    downloadsDir =
        Directory('${tempRoot.path}${Platform.pathSeparator}downloads')
          ..createSync();

    PathProviderPlatform.instance = _TestPathProvider(
      docsPath: docsDir.path,
      downloadsPath: downloadsDir.path,
    );
    SharedPreferences.setMockInitialValues({});
    await FuelService.instance.init();
  });

  tearDown(() {
    if (tempRoot.existsSync()) {
      tempRoot.deleteSync(recursive: true);
    }
  });

  test('Manual KM override persists across reload and resets cleanly to GPS',
      () async {
    // 100 km GPS ride recorded after fill.
    File('${docsDir.path}${Platform.pathSeparator}ride_1700000100.json')
        .writeAsStringSync(jsonEncode({
      'date': '2026-12-20T10:00:00.000',
      'distance': 100000.0,
      'topSpeed': 70.0,
      'duration': '01:30:00',
      'route': [],
    }));

    await FuelService.instance.addFill(
      DateTime(2026, 12, 19, 8, 0),
      4.0,
      costInr: 400.0,
    );

    expect(FuelService.instance.latestFill?.distanceSinceFillKm,
        closeTo(100.0, 0.01));
    expect(FuelService.instance.latestFill?.mileage, closeTo(25.0, 0.01));

    // User remembers they missed a 12 km ride, edits KM driven to 112 km.
    final id = FuelService.instance.latestFill!.id;
    await FuelService.instance.updateFillDistance(id, manualDistanceKm: 112.0);

    // Reload from disk and verify override persists.
    await FuelService.instance.loadFills();
    expect(FuelService.instance.latestFill?.isDistanceManuallyAdjusted, isTrue);
    expect(FuelService.instance.latestFill?.distanceSinceFillKm,
        closeTo(112.0, 0.01));
    expect(FuelService.instance.latestFill?.mileage, closeTo(28.0, 0.01));

    // Reset back to GPS distance.
    await FuelService.instance.updateFillDistance(id, resetToGps: true);
    expect(
        FuelService.instance.latestFill?.isDistanceManuallyAdjusted, isFalse);
    expect(FuelService.instance.latestFill?.distanceSinceFillKm,
        closeTo(100.0, 0.01));
  });

  test('Consecutive odometer readings override partial GPS tracking',
      () async {
    // Only 88 km tracked via GPS between two fills.
    File('${docsDir.path}${Platform.pathSeparator}ride_1700000200.json')
        .writeAsStringSync(jsonEncode({
      'date': '2026-12-15T10:00:00.000',
      'distance': 88000.0,
      'topSpeed': 68.0,
      'duration': '01:15:00',
      'route': [],
    }));

    await FuelService.instance.addFill(
      DateTime(2026, 12, 10, 9, 0),
      5.0,
      costInr: 500.0,
      odometerKm: 12400.0,
    );
    await FuelService.instance.addFill(
      DateTime(2026, 12, 18, 9, 0),
      4.0,
      costInr: 400.0,
      odometerKm: 12500.0,
    );

    // Older fill uses odo delta (12500 - 12400 = 100 km) instead of 88 km GPS.
    final olderFill = FuelService.instance.fills.last;
    expect(olderFill.distanceSinceFillKm, closeTo(100.0, 0.01));
    expect(olderFill.mileage, closeTo(20.0, 0.01));
  });

  testWidgets('FuelPage edits KM with +10 km chip and shows no duplicate COST/L',
      (WidgetTester tester) async {
    await tester.runAsync(() async {
      File('${docsDir.path}${Platform.pathSeparator}ride_1700000300.json')
          .writeAsStringSync(jsonEncode({
        'date': '2026-12-20T10:00:00.000',
        'distance': 100000.0,
        'topSpeed': 70.0,
        'duration': '01:00:00',
        'route': [],
      }));
      await FuelService.instance.addFill(
        DateTime(2026, 12, 19, 8, 0),
        4.0,
        costInr: 400.0,
      );
    });

    await tester.pumpWidget(const MaterialApp(home: FuelPage()));
    await tester.pumpAndSettle();

    // Verify COST/L appears only once (no duplicate bug).
    expect(find.text('COST/L'), findsOneWidget);
    expect(find.text('TOTAL FUEL'), findsOneWidget);

    // Tap the KM SINCE FILL card to edit KM driven.
    await tester.tap(find.text('KM SINCE FILL'));
    await tester.pumpAndSettle();

    expect(find.text('EDIT KM DRIVEN'), findsOneWidget);
    await tester.tap(find.text('+10 km'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('SAVE'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('SAVE'));
      for (int i = 0; i < 50; i++) {
        if ((FuelService.instance.latestFill?.mileage ?? 0) > 27.0) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();

    expect(FuelService.instance.latestDistanceSinceFillKm, closeTo(110.0, 0.1));
    expect(find.text('EDITED'), findsWidgets);
  });

  testWidgets('FuelDashboard charts render safely with identical fill values',
      (WidgetTester tester) async {
    await tester.runAsync(() async {
      File('${docsDir.path}${Platform.pathSeparator}ride_1700000400.json')
          .writeAsStringSync(jsonEncode({
        'date': '2026-12-10T10:00:00.000',
        'distance': 100000.0,
        'topSpeed': 60.0,
        'duration': '01:00:00',
        'route': [],
      }));
      File('${docsDir.path}${Platform.pathSeparator}ride_1700000401.json')
          .writeAsStringSync(jsonEncode({
        'date': '2026-12-15T10:00:00.000',
        'distance': 100000.0,
        'topSpeed': 60.0,
        'duration': '01:00:00',
        'route': [],
      }));

      await FuelService.instance.addFill(
        DateTime(2026, 12, 9, 8, 0),
        5.0,
        costInr: 500.0,
      );
      await FuelService.instance.addFill(
        DateTime(2026, 12, 14, 8, 0),
        5.0,
        costInr: 500.0,
      );
    });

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

    expect(find.text('Mileage Trend (KM/L)'), findsOneWidget);
    expect(find.text('Petrol Rate Trend (₹/L)'), findsOneWidget);
    expect(find.text('Efficiency Trend (KM/₹)'), findsOneWidget);
  });
}
