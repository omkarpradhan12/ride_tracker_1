import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ride_tracker_1/pages/history_page.dart';
import 'package:ride_tracker_1/pages/ride_details_page.dart';
import 'package:ride_tracker_1/services/settings_service.dart';
import 'package:ride_tracker_1/widgets/ride_map_widgets.dart';

class _Phase3PathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  final String docsPath;
  _Phase3PathProvider(this.docsPath);

  @override
  Future<String?> getApplicationDocumentsPath() async => docsPath;
}

const List<int> _transparentPng = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
];

class _MockTileHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _MockHttpClient();
}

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
  }) {
    return Stream<List<int>>.value(_transparentPng).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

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

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.instance.init();
  });

  test('MapLayerStyle persists via SettingsService and updates TileLayer URL',
      () async {
    expect(SettingsService.instance.mapLayerStyle, MapLayerStyle.dark);

    await SettingsService.instance.setMapLayerStyle(MapLayerStyle.terrain);
    expect(SettingsService.instance.mapLayerStyle, MapLayerStyle.terrain);

    final terrainLayer =
        RideMapWidgets.osmTileLayer(style: MapLayerStyle.terrain);
    expect(terrainLayer.urlTemplate, contains('opentopomap.org'));

    final darkLayer = RideMapWidgets.osmTileLayer(style: MapLayerStyle.dark);
    expect(darkLayer.tileBuilder, isNotNull);

    final osmLayer = RideMapWidgets.osmTileLayer(style: MapLayerStyle.osm);
    expect(osmLayer.tileBuilder, isNull);
  });

  test('build3dElevationPolylines creates ground shadow and lifted segments',
      () {
    final route = [
      const LatLng(18.5200, 73.8500),
      const LatLng(18.5250, 73.8550),
      const LatLng(18.5300, 73.8600),
    ];
    final elevs = [550.0, 610.0, 670.0];

    final polylines = RideMapWidgets.build3dElevationPolylines(route, elevs);
    // 1 ground shadow + 1 dark rim + 2 colored lifted segments = 4 polylines.
    expect(polylines.length, 4);
    expect(polylines[2].points.first.latitude, closeTo(route[0].latitude, 1e-6));
    expect(polylines[3].points.last.latitude, greaterThan(route[2].latitude));
  });

  testWidgets(
      'RideDetailsPage switches between Speed, 3D Elev, and 3D Orbit views',
      (WidgetTester tester) async {
    final rideData = {
      'name': 'Sinhagad Ghat',
      'date': '2026-12-21T07:00:00.000',
      'distance': 24500.0,
      'topSpeed': 88.4,
      'avgSpeed': 44.2,
      'duration': '00:33:15',
      'elevationGain': 420.0,
      'maxElevation': 1120.0,
      'route': [
        [18.450, 73.800],
        [18.460, 73.790],
        [18.470, 73.780],
        [18.480, 73.770],
      ],
      'segmentSpeeds': [38.0, 52.0, 82.0],
      'elevations': [580.0, 740.0, 960.0, 1120.0],
    };

    await tester.pumpWidget(
      MaterialApp(home: RideDetailsPage(rideData: rideData)),
    );
    await tester.pumpAndSettle();

    expect(find.text('SPEED'), findsOneWidget);
    expect(find.text('3D ELEV'), findsOneWidget);
    expect(find.text('3D ORBIT'), findsOneWidget);
    expect(find.text('ELEVATION PROFILE'), findsOneWidget);

    await tester.tap(find.text('3D ELEV'));
    await tester.pumpAndSettle();
    expect(find.text('▲ 1120m'), findsOneWidget);

    await tester.tap(find.text('3D ORBIT'));
    await tester.pumpAndSettle();
    expect(
      find.text('Drag to orbit & tilt 3D terrain ribbon'),
      findsOneWidget,
    );
  });

  testWidgets('HistoryPage renders active totals summary header',
      (WidgetTester tester) async {
    final tempDir = Directory.systemTemp.createTempSync('swiftride_hist_');
    PathProviderPlatform.instance = _Phase3PathProvider(tempDir.path);

    try {
      File('${tempDir.path}${Platform.pathSeparator}ride_1700000500.json')
          .writeAsStringSync(jsonEncode({
        'date': '2026-12-22T08:00:00.000',
        'distance': 15200.0,
        'topSpeed': 76.0,
        'duration': '00:30:00',
        'route': [],
      }));

      await tester.pumpWidget(const MaterialApp(home: HistoryPage()));
      for (int i = 0; i < 30; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
        if (find.text('RIDES').evaluate().isNotEmpty) break;
      }
      await tester.pumpAndSettle();

      expect(find.text('RIDES'), findsOneWidget);
      expect(find.text('15.2 km'), findsOneWidget);
      expect(find.text('30m'), findsOneWidget);
      expect(find.text('76 km/h'), findsOneWidget);
    } finally {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      try {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  });
}
