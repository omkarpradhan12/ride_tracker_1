import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ride_tracker_1/pages/fuel_page.dart';
import 'package:ride_tracker_1/services/fuel_service.dart';
import 'package:ride_tracker_1/services/monthly_report_service.dart';
import 'package:ride_tracker_1/services/ride_service.dart';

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
    tempRoot = Directory.systemTemp.createTempSync('swiftride_test_');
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

  test(
      'Auto-exports prior month rides, removes old rides & photos, and preserves mileage in separate file',
      () async {
    // 1. Create a local photo referenced by the November ride.
    final photoFile =
        File('${docsDir.path}${Platform.pathSeparator}photo_nov.jpg')
          ..writeAsBytesSync([1, 2, 3, 4]);

    // 2. Create a November ride (20 km) and a December ride (30 km).
    final novRideFile =
        File('${docsDir.path}${Platform.pathSeparator}ride_1700000001.json');
    novRideFile.writeAsStringSync(jsonEncode({
      'date': '2026-11-28T10:00:00.000',
      'distance': 20000.0,
      'topSpeed': 82.5,
      'duration': '00:30:00',
      'route': [
        [18.5204, 73.8567],
        [18.5304, 73.8667],
      ],
      'segmentSpeeds': [45.0],
      'photos': [
        {
          'filePath': photoFile.path,
          'latitude': 18.5204,
          'longitude': 73.8567,
          'timestamp': '2026-11-28T10:15:00.000',
        }
      ],
    }));

    final decRideFile =
        File('${docsDir.path}${Platform.pathSeparator}ride_1700000002.json');
    decRideFile.writeAsStringSync(jsonEncode({
      'date': '2026-12-02T09:00:00.000',
      'distance': 30000.0,
      'topSpeed': 75.0,
      'duration': '00:45:00',
      'route': [
        [18.5204, 73.8567],
        [18.5404, 73.8767],
      ],
      'segmentSpeeds': [50.0],
      'photos': [],
    }));

    // 3. Add a fuel fill on Nov 25 (5 liters) bridging across Nov + Dec.
    await FuelService.instance.addFill(
      DateTime(2026, 11, 25, 8, 0),
      5.0,
      costInr: 500.0,
    );

    // Before export: 50 km / 5 L = 10.0 km/L.
    expect(FuelService.instance.latestFill?.mileage, closeTo(10.0, 0.01));

    // 4. Run auto-export as of December 5, 2026.
    final outcome = await MonthlyReportService.instance.runAutoExportIfNeeded(
      now: DateTime(2026, 12, 5, 11, 0),
    );

    expect(outcome.didExport, isTrue);
    expect(outcome.exportedRideCount, 1);
    expect(outcome.exportedMonthLabels, ['November 2026']);
    expect(outcome.reportFiles.length, 1);

    // Verify exported JSON contents.
    final reportData =
        jsonDecode(await outcome.reportFiles.first.readAsString())
            as Map<String, dynamic>;
    expect(reportData['month'], '2026-11');
    expect((reportData['rides'] as List).length, 1);
    expect((reportData['fuel_fills'] as List).length, 1);
    expect(reportData['summary']['totalDistanceKm'], 20.0);

    // Verify November ride + photo removed, December ride kept.
    expect(novRideFile.existsSync(), isFalse);
    expect(photoFile.existsSync(), isFalse);
    expect(decRideFile.existsSync(), isTrue);

    // Verify separate updated mileage file exists and survives reload.
    final mileageFile =
        File('${docsDir.path}${Platform.pathSeparator}mileage_data.json');
    expect(mileageFile.existsSync(), isTrue);

    await FuelService.instance.loadFills();
    expect(FuelService.instance.latestFill?.distanceSinceFillKm,
        closeTo(50.0, 0.01));
    expect(FuelService.instance.latestFill?.mileage, closeTo(10.0, 0.01));

    // 5. Verify restoring rides from JSON report brings November ride back
    // without double-counting mileage.
    final restoredCount = await MonthlyReportService.instance
        .restoreReportRidesToApp(outcome.reportFiles.first);
    expect(restoredCount, 1);
    expect(FuelService.instance.latestFill?.distanceSinceFillKm,
        closeTo(50.0, 0.01));
  });

  testWidgets('FuelPage shows last 10 refuels by default and toggles older ones',
      (WidgetTester tester) async {
    await tester.runAsync(() async {
      for (int i = 0; i < 12; i++) {
        await FuelService.instance.addFill(
          DateTime(2026, 12, 1).add(Duration(days: i)),
          4.0 + i * 0.1,
          costInr: 400.0 + i * 10,
        );
      }
    });

    await tester.pumpWidget(const MaterialApp(home: FuelPage()));
    await tester.pumpAndSettle();

    // Scroll to the bottom of the 10-item list to reveal the Load Older button.
    await tester.scrollUntilVisible(
      find.text('LOAD OLDER REFUELS (2 hidden)'),
      200.0,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('LOAD OLDER REFUELS (2 hidden)'));
    await tester.pumpAndSettle();
    expect(find.text('LOAD OLDER REFUELS (2 hidden)'), findsOneWidget);
    // Oldest fill (Dec 01, 2026) should still be hidden.
    expect(find.text('Dec 01, 2026'), findsNothing);

    await tester.tap(find.text('LOAD OLDER REFUELS (2 hidden)'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('SHOW LAST 10 ONLY'),
      200.0,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('SHOW LAST 10 ONLY'));
    await tester.pumpAndSettle();
    expect(find.text('SHOW LAST 10 ONLY'), findsOneWidget);
    expect(find.text('Dec 01, 2026'), findsOneWidget);

    // Collapse back to last 10.
    await tester.tap(find.text('SHOW LAST 10 ONLY'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('LOAD OLDER REFUELS (2 hidden)'),
      200.0,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('LOAD OLDER REFUELS (2 hidden)'));
    await tester.pumpAndSettle();
    expect(find.text('LOAD OLDER REFUELS (2 hidden)'), findsOneWidget);
    expect(find.text('Dec 01, 2026'), findsNothing);
  });

  test('restoreFromBackup merges fuel fills and mileage data with existing data',
      () async {
    await FuelService.instance.addFill(
      DateTime(2026, 12, 20, 9, 0),
      3.0,
      costInr: 300.0,
    );

    final externalBackup =
        File('${tempRoot.path}${Platform.pathSeparator}phone_backup.json');
    externalBackup.writeAsStringSync(jsonEncode({
      'backup_timestamp': '2026-12-22T18:52:00.000',
      'rides': [
        {
          'date': '2026-12-10T10:00:00.000',
          'distance': 45000.0,
          'topSpeed': 72.0,
          'duration': '01:00:00',
          'route': [
            [18.52, 73.85],
            [18.55, 73.88],
          ],
        }
      ],
      'fuel_fills': [
        {
          'id': 'phone_fill_1',
          'date': '2026-12-09T08:00:00.000',
          'liters': 5.0,
          'costInr': 500.0,
        }
      ],
    }));

    final status = await RideService.instance.restoreFromBackup(externalBackup);
    expect(status, contains('1 rides'));
    expect(status, contains('1 fuel fills'));
    expect(FuelService.instance.fills.length, 2);

    final restoredFill = FuelService.instance.fills
        .firstWhere((f) => f.id == 'phone_fill_1');
    expect(restoredFill.distanceSinceFillKm, closeTo(45.0, 0.01));
    expect(restoredFill.mileage, closeTo(9.0, 0.01));
  });

  test('importExternalReport copies report into monthly_reports directory',
      () async {
    final externalReport =
        File('${tempRoot.path}${Platform.pathSeparator}oct_report.json');
    externalReport.writeAsStringSync(jsonEncode({
      'reportType': 'monthly',
      'month': '2026-10',
      'monthLabel': 'October 2026',
      'rides': [
        {
          'date': '2026-10-14T08:00:00.000',
          'distance': 15000.0,
          'topSpeed': 60.0,
          'duration': '00:25:00',
          'route': [],
        }
      ],
    }));

    final imported = await MonthlyReportService.instance.importExternalReport(
      externalReport,
      'oct_report.json',
    );
    expect(imported, isNotNull);
    expect(imported!.existsSync(), isTrue);

    final reports = await MonthlyReportService.instance.getAvailableReports();
    expect(reports.any((f) => f.path == imported.path), isTrue);
  });
}
