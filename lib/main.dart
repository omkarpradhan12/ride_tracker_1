import 'package:flutter/material.dart';
import 'package:quick_actions/quick_actions.dart';

import 'pages/fuel_page.dart';
import 'pages/garage_page.dart';
import 'pages/history_page.dart';
import 'pages/live_page.dart';
import 'pages/settings_page.dart';
import 'services/fuel_service.dart';
import 'services/monthly_report_service.dart';
import 'services/notification_service.dart';
import 'services/ride_merge_service.dart';
import 'services/service_tracker_service.dart';
import 'services/settings_service.dart';
import 'theme/app_theme.dart';

export 'models/ride_photo.dart';
export 'pages/garage_page.dart';
export 'pages/history_page.dart';
export 'pages/live_page.dart';
export 'pages/ride_details_page.dart';
export 'pages/settings_page.dart';
export 'services/notification_service.dart';

Color colorForSpeed(double speedKmH) {
  return SettingsService.instance.getColorForSpeed(speedKmH);
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await RideNotificationService.instance.init();
  RideNotificationService.instance.listenBackgroundChannel();
  await SettingsService.instance.init();
  await FuelService.instance.init();
  await ServiceTrackerService.instance.init();
  runApp(
    ListenableBuilder(
      listenable: SettingsService.instance,
      builder: (context, _) => MaterialApp(
        theme: SwiftTheme.buildTheme(),
        // ignore: prefer_const_constructors
        home: MainNavigation(),
        debugShowCheckedModeBanner: false,
      ),
    ),
  );
}

class MainNavigation extends StatefulWidget {
  const MainNavigation({super.key});
  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation>
    with WidgetsBindingObserver {
  final QuickActions quickActions = const QuickActions();
  int _currentIndex = 0;
  final GlobalKey<GPSDashboardState> _gpsDashboardKey =
      GlobalKey<GPSDashboardState>();
  final GlobalKey<HistoryPageState> _historyKey = GlobalKey<HistoryPageState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _setupQuickActions();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _runLifecycleHousekeeping();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _runLifecycleHousekeeping();
    }
  }

  Future<void> _runLifecycleHousekeeping() async {
    await _checkMonthlyAutoExport();
    await _checkAutoBundleCommutes();
    await ServiceTrackerService.instance.checkAndNotifyIfDue();
  }

  Future<void> _checkAutoBundleCommutes() async {
    final res = await RideMergeService.instance.runAutoBundleIfNeeded();
    if (!mounted || !res.didBundle) return;
    _historyKey.currentState?.reload();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Auto-bundled ${res.ridesBundled} commute ride(s) into ${res.stacksCreated + res.stacksUpdated} stack(s).',
        ),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  Future<void> _checkMonthlyAutoExport() async {
    final outcome = await MonthlyReportService.instance.runAutoExportIfNeeded();
    if (!mounted || !outcome.didExport) return;
    _historyKey.currentState?.reload();
    final locationHint = outcome.savedToFallbackDir
        ? 'app storage (monthly_reports)'
        : 'Downloads';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Auto-exported ${outcome.exportedMonthLabels.join(", ")} '
          '(${outcome.exportedRideCount} ride${outcome.exportedRideCount == 1 ? '' : 's'}) to $locationHint.',
        ),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  void _setupQuickActions() {
    quickActions.setShortcutItems(const <ShortcutItem>[
      ShortcutItem(
        type: 'action_start',
        localizedTitle: 'Start Ride',
        icon: 'play_arrow',
      ),
      ShortcutItem(
        type: 'action_stop',
        localizedTitle: 'Stop Ride',
        icon: 'stop',
      ),
    ]);
    quickActions.initialize((type) {
      if (!mounted) return;
      setState(() => _currentIndex = 0);
      if (type == 'action_start') {
        _gpsDashboardKey.currentState?.startRide();
      } else if (type == 'action_stop') {
        _gpsDashboardKey.currentState?.stopRide();
      }
    });
  }

  void _onRideSaved(String savedFilePath) {
    _historyKey.currentState?.reload();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Ride saved!'),
        duration: const Duration(seconds: 5),
        action: SnackBarAction(
          label: 'NAME RIDE',
          textColor: SwiftTheme.accent,
          onPressed: () {
            _historyKey.currentState?.renameRideByPath(savedFilePath);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SwiftTheme.bgBase,
      body: IndexedStack(
        index: _currentIndex,
        children: [
          GPSDashboard(key: _gpsDashboardKey, onRideSaved: _onRideSaved),
          HistoryPage(key: _historyKey),
          // ignore: prefer_const_constructors
          FuelPage(),
          // ignore: prefer_const_constructors
          GaragePage(),
          SettingsPage(
            onRidesChanged: () => _historyKey.currentState?.reload(),
          ),
        ],
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentIndex,
        backgroundColor: SwiftTheme.surface,
        selectedItemColor: SwiftTheme.accent,
        unselectedItemColor: Colors.white30,
        type: BottomNavigationBarType.fixed,
        onTap: (index) {
          setState(() => _currentIndex = index);
          if (index == 1) _historyKey.currentState?.reload();
        },
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.bolt), label: "Live"),
          BottomNavigationBarItem(icon: Icon(Icons.history), label: "Logs"),
          BottomNavigationBarItem(
            icon: Icon(Icons.local_gas_station),
            label: "Petrol",
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.build_circle_outlined),
            label: "Garage",
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.settings),
            label: "Settings",
          ),
        ],
      ),
    );
  }
}
