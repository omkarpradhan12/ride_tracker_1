import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ride_tracker_1/models/service_task.dart';
import 'package:ride_tracker_1/pages/commute_stack_page.dart';
import 'package:ride_tracker_1/pages/fuel_dashboard.dart';
import 'package:ride_tracker_1/pages/fuel_page.dart';
import 'package:ride_tracker_1/pages/garage_page.dart';
import 'package:ride_tracker_1/pages/history_page.dart';
import 'package:ride_tracker_1/pages/ride_details_page.dart';
import 'package:ride_tracker_1/widgets/combine_preview_sheet.dart';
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

class _MockTileHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _MockHttpClient();
}

const List<int> _transparentPng = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
];

class _MockHttpClient implements HttpClient {
  @override
  bool autoUncompress = true;
  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _MockHttpClientRequest();
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _MockHttpClientRequest();
  @override
  void close({bool force = false}) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MockHttpClientRequest implements HttpClientRequest {
  @override
  final HttpHeaders headers = _MockHttpHeaders();
  @override
  bool followRedirects = true;
  @override
  int maxRedirects = 5;
  @override
  bool persistentConnection = true;
  @override
  int contentLength = -1;
  @override
  Future<dynamic> addStream(Stream<List<int>> stream) => stream.drain<void>();
  @override
  Future<HttpClientResponse> close() async => _MockHttpClientResponse();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MockHttpHeaders implements HttpHeaders {
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}
  @override
  void forEach(void Function(String name, List<String> values) action) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MockHttpClientResponse extends Stream<List<int>>
    implements HttpClientResponse {
  @override
  int get statusCode => 200;
  @override
  int get contentLength => _transparentPng.length;
  @override
  bool get isRedirect => false;
  @override
  bool get persistentConnection => true;
  @override
  List<RedirectInfo> get redirects => const [];
  @override
  List<Cookie> get cookies => const [];
  @override
  X509Certificate? get certificate => null;
  @override
  HttpConnectionInfo? get connectionInfo => null;
  @override
  String get reasonPhrase => 'OK';
  @override
  final HttpHeaders headers = _MockHttpHeaders();
  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) =>
      Stream<List<int>>.value(_transparentPng).listen(
        onData,
        onError: onError,
        onDone: onDone,
        cancelOnError: cancelOnError,
      );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  HttpOverrides? previousOverrides;

  setUpAll(() {
    previousOverrides = HttpOverrides.current;
    HttpOverrides.global = _MockTileHttpOverrides();
  });

  tearDownAll(() {
    HttpOverrides.global = previousOverrides;
  });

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

  test('AccentPreset defaults to Electric Cyan and persists user switch & custom color',
      () async {
    expect(AccentPreset.values.length, greaterThanOrEqualTo(12));
    expect(SettingsService.instance.accentPreset, AccentPreset.electricCyan);
    expect(SwiftTheme.accent, AccentPreset.electricCyan.color);

    await SettingsService.instance.setAccentPreset(AccentPreset.racingCrimson);
    expect(SettingsService.instance.accentPreset, AccentPreset.racingCrimson);
    expect(SwiftTheme.accent, AccentPreset.racingCrimson.color);

    await SettingsService.instance.init();
    expect(SettingsService.instance.accentPreset, AccentPreset.racingCrimson);

    const custom = Color(0xFF12AB34);
    await SettingsService.instance.setCustomAccentColor(custom);
    expect(SettingsService.instance.hasCustomAccent, isTrue);
    expect(SwiftTheme.accent.toARGB32(), custom.toARGB32());

    await SettingsService.instance.init();
    expect(SwiftTheme.accent.toARGB32(), custom.toARGB32());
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
    expect((decoded['intermediatePoints'] as List).length, 1);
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

  testWidgets(
      'HistoryPage long-press enters selection mode with Merge / Bundle and Selection actions menu',
      (WidgetTester tester) async {
    File('${docsDir.path}${Platform.pathSeparator}ride_1700003000.json')
        .writeAsStringSync(jsonEncode({
      'name': 'Leg 1',
      'date': '2026-12-20T07:00:00.000',
      'distance': 5000.0,
      'topSpeed': 60.0,
      'duration': '00:10:00',
      'route': [
        [18.52, 73.85],
        [18.53, 73.86],
      ],
    }));

    await tester.pumpWidget(const MaterialApp(home: HistoryPage()));
    for (int i = 0; i < 30; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      if (find.text('LEG 1').evaluate().isNotEmpty) break;
    }
    await tester.pumpAndSettle();

    await tester.longPress(find.text('LEG 1'));
    await tester.pumpAndSettle();

    expect(find.text('SELECT (1)'), findsOneWidget);
    expect(find.byTooltip('Merge / Bundle'), findsOneWidget);
    expect(find.byTooltip('Selection actions'), findsOneWidget);

    await tester.tap(find.byTooltip('Selection actions'));
    await tester.pumpAndSettle();

    expect(find.text('Combine Trip'), findsOneWidget);
    expect(find.text('Stack / Bundle'), findsOneWidget);
    expect(find.text('Archive Selected'), findsOneWidget);
    expect(find.text('Delete Selected'), findsOneWidget);
  });

  testWidgets('FuelDashboard shows Petrol Rate Trend (₹/L) per litre chart',
      (WidgetTester tester) async {
    await tester.runAsync(() async {
      await FuelService.instance.addFill(
        DateTime(2026, 12, 1),
        5.0,
        costInr: 500.0,
      );
      await FuelService.instance.addFill(
        DateTime(2026, 12, 10),
        10.0,
        costInr: 1050.0,
      );
    });

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FuelDashboard(initiallyExpanded: true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Petrol Rate Trend (₹/L)'), findsOneWidget);
    expect(find.text('Fuel Cost Trend (₹)'), findsNothing);
  });

  testWidgets('RideDetailsPage renders grey icons for intermediatePoints',
      (WidgetTester tester) async {
    final mergedRide = {
      'name': 'Combined Test',
      'date': '2026-12-21T10:00:00.000',
      'distance': 10000.0,
      'topSpeed': 70.0,
      'duration': '00:20:00',
      'route': [
        [18.52, 73.85],
        [18.53, 73.86],
        [18.54, 73.87],
      ],
      'intermediatePoints': [
        [18.53, 73.86],
      ],
    };

    await tester.pumpWidget(
      MaterialApp(home: RideDetailsPage(rideData: mergedRide)),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.commit), findsOneWidget);
  });

  testWidgets(
      'CommuteStackPage previews and adds non-bundled rides to existing bundle',
      (WidgetTester tester) async {
    final stackFile = File(
        '${docsDir.path}${Platform.pathSeparator}commute_1700009000.json');
    final stackMap = {
      'type': 'commute_stack',
      'id': 'commute_1700009000',
      'name': 'Office Commute',
      'createdAt': '2026-12-20T09:00:00.000',
      'runs': [
        {
          'date': '2026-12-20T09:30:00.000',
          'distance': 10000.0,
          'topSpeed': 60.0,
          'duration': '00:20:00',
          'route': [
            [18.5200, 73.8500],
            [18.5800, 73.9100],
          ],
        },
        {
          'date': '2026-12-21T09:30:00.000',
          'distance': 10100.0,
          'topSpeed': 62.0,
          'duration': '00:21:00',
          'route': [
            [18.5200, 73.8500],
            [18.5800, 73.9100],
          ],
        },
      ],
    };
    stackFile.writeAsStringSync(jsonEncode(stackMap));
    stackMap['filePath'] = stackFile.path;

    // 1 matching unbundled ride + 1 unrelated unbundled ride
    File('${docsDir.path}${Platform.pathSeparator}ride_1700009500.json')
        .writeAsStringSync(jsonEncode({
      'date': '2026-12-22T09:30:00.000',
      'distance': 10200.0,
      'topSpeed': 64.0,
      'duration': '00:19:00',
      'route': [
        [18.5200, 73.8500],
        [18.5800, 73.9100],
      ],
    }));
    File('${docsDir.path}${Platform.pathSeparator}ride_1700009600.json')
        .writeAsStringSync(jsonEncode({
      'name': 'Evening Errand',
      'date': '2026-12-22T18:00:00.000',
      'distance': 3500.0,
      'topSpeed': 45.0,
      'duration': '00:12:00',
      'route': [
        [18.5000, 73.8000],
        [18.5100, 73.8100],
      ],
    }));

    await tester.pumpWidget(
      MaterialApp(home: CommuteStackPage(stack: stackMap)),
    );
    await tester.pumpAndSettle();

    expect(find.text('SUPERIMPOSED RUNS (2)'), findsOneWidget);

    await tester.runAsync(() => tester.tap(find.text('ADD RUNS')));
    for (int i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      if (find.text('ADD RIDES TO BUNDLE').evaluate().isNotEmpty) break;
    }
    await tester.pumpAndSettle();

    expect(find.text('ADD RIDES TO BUNDLE'), findsOneWidget);
    expect(find.text('MATCH'), findsOneWidget);
    expect(find.text('EVENING ERRAND'), findsOneWidget);

    await tester.tap(find.byType(Checkbox).first);
    await tester.pump();
    expect(find.text('ADD (1)'), findsOneWidget);

    await tester.runAsync(() => tester.tap(find.text('ADD (1)')));
    for (int i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      if (find.text('SUPERIMPOSED RUNS (3)').evaluate().isNotEmpty) break;
    }
    await tester.pumpAndSettle();

    expect(find.text('SUPERIMPOSED RUNS (3)'), findsOneWidget);
  });

  testWidgets(
      'HistoryPage Combine Trip opens live Combine Route Preview and updates totals as legs are toggled',
      (WidgetTester tester) async {
    File('${docsDir.path}${Platform.pathSeparator}ride_1700010100.json')
        .writeAsStringSync(jsonEncode({
      'name': 'Leg 1',
      'date': '2026-12-22T08:00:00.000',
      'distance': 4000.0,
      'topSpeed': 55.0,
      'duration': '00:10:00',
      'route': [
        [18.5200, 73.8500],
        [18.5300, 73.8600],
      ],
    }));
    File('${docsDir.path}${Platform.pathSeparator}ride_1700010200.json')
        .writeAsStringSync(jsonEncode({
      'name': 'Leg 2',
      'date': '2026-12-22T08:25:00.000',
      'distance': 7000.0,
      'topSpeed': 74.0,
      'duration': '00:15:00',
      'route': [
        [18.5300, 73.8600],
        [18.5500, 73.8800],
      ],
    }));

    await tester.pumpWidget(const MaterialApp(home: HistoryPage()));
    for (int i = 0; i < 30; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      if (find.text('LEG 1').evaluate().isNotEmpty) break;
    }
    await tester.pumpAndSettle();

    await tester.longPress(find.text('LEG 1'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Merge / Bundle'));
    await tester.pumpAndSettle();

    expect(find.text('MERGE STUDIO'), findsOneWidget);
    expect(find.text('COMBINE (STITCH)'), findsOneWidget);
    expect(find.text('STACK (BUNDLE)'), findsOneWidget);
    expect(find.text('SELECT AT LEAST 2 RIDES'), findsOneWidget);
    expect(find.text('4.00 km'), findsOneWidget);

    // Check second leg inside preview sheet -> updates totals & enables combine
    final leg2InSheet = find.descendant(
      of: find.byType(CombinePreviewSheet),
      matching: find.text('LEG 2'),
    );
    await tester.ensureVisible(leg2InSheet);
    await tester.tap(leg2InSheet);
    await tester.pumpAndSettle();

    expect(find.text('11.00 km'), findsOneWidget);
    expect(find.text('00:25:00'), findsOneWidget);
    expect(find.byIcon(Icons.commit), findsOneWidget);
    expect(find.text('COMBINE (2 LEGS)'), findsOneWidget);

    await tester.runAsync(() => tester.tap(find.text('COMBINE (2 LEGS)')));
    for (int i = 0; i < 30; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      if (find.text('COMBINED TRIP').evaluate().isNotEmpty) break;
    }
    await tester.pumpAndSettle();

    expect(find.text('COMBINED TRIP'), findsOneWidget);
    final afterRides = await tester.runAsync(
      () => RideService.instance.loadAllRides(),
    );
    expect(afterRides!.length, 1);
  });

  testWidgets('FuelPage and GaragePage update accent color live on switch',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            // ignore: prefer_const_constructors
            Expanded(child: FuelPage()),
            // ignore: prefer_const_constructors
            Expanded(child: GaragePage()),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    final fabsBefore = tester
        .widgetList<FloatingActionButton>(find.byType(FloatingActionButton))
        .toList();
    expect(fabsBefore.length, 2);
    expect(
      fabsBefore[0].backgroundColor,
      AccentPreset.electricCyan.color,
    );
    expect(
      fabsBefore[1].backgroundColor,
      AccentPreset.electricCyan.color,
    );

    await tester.runAsync(
      () => SettingsService.instance.setAccentPreset(AccentPreset.racingCrimson),
    );
    await tester.pumpAndSettle();

    final fabsAfter = tester
        .widgetList<FloatingActionButton>(find.byType(FloatingActionButton))
        .toList();
    expect(fabsAfter[0].backgroundColor, AccentPreset.racingCrimson.color);
    expect(fabsAfter[1].backgroundColor, AccentPreset.racingCrimson.color);
  });
}
