import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Wraps `flutter_local_notifications` and exposes pause/resume/stop actions.
///
/// Action tap callbacks are routed back via simple callbacks so `GPSDashboard`
/// can update its own state without a global singleton holding widget refs.
class RideNotificationService {
  RideNotificationService._();
  static final RideNotificationService instance = RideNotificationService._();

  static const int _notifId = 42;
  static const int _serviceNotifId = 43;
  static const String _channelId = 'swiftride_tracking';
  static const String _channelName = 'SwiftRide Tracking';
  static const String _serviceChannelId = 'swiftride_service';
  static const String _serviceChannelName = 'Bike Care Reminders';

  static const String actionPause = 'ride_pause';
  static const String actionResume = 'ride_resume';
  static const String actionStop = 'ride_stop';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  VoidCallback? onPauseTapped;
  VoidCallback? onResumeTapped;
  VoidCallback? onStopTapped;

  Future<void> init() async {
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    await _plugin.initialize(
      const InitializationSettings(android: androidInit),
      onDidReceiveNotificationResponse: _onAction,
      onDidReceiveBackgroundNotificationResponse: _onBackgroundAction,
    );
  }

  void _onAction(NotificationResponse r) => _dispatch(r.actionId);

  @pragma('vm:entry-point')
  static void _onBackgroundAction(NotificationResponse r) {
    // Background isolate -> foreground via platform channel when available.
    try {
      _backgroundActionChannel.invokeMethod('notifAction', r.actionId);
    } catch (_) {}
  }

  static const MethodChannel _backgroundActionChannel =
      MethodChannel('swiftride/notif_background');

  void _dispatch(String? actionId) {
    switch (actionId) {
      case actionPause:
        onPauseTapped?.call();
        break;
      case actionResume:
        onResumeTapped?.call();
        break;
      case actionStop:
        onStopTapped?.call();
        break;
    }
  }

  /// Listens for background-originated notification taps forwarded via platform channel.
  void listenBackgroundChannel() {
    _backgroundActionChannel.setMethodCallHandler((call) async {
      if (call.method == 'notifAction') {
        _dispatch(call.arguments as String?);
      }
    });
  }

  Future<void> showTracking({
    required bool isPaused,
    bool isAutoPaused = false,
  }) async {
    final androidDetails = AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: 'SwiftRide active ride notification',
      importance: Importance.low,
      priority: Priority.low,
      ongoing: true,
      showWhen: false,
      actions: [
        AndroidNotificationAction(
          isPaused ? actionResume : actionPause,
          isPaused ? '▶ Resume' : '⏸ Pause',
          showsUserInterface: true,
          cancelNotification: false,
        ),
        const AndroidNotificationAction(
          actionStop,
          '■ Stop',
          showsUserInterface: true,
          cancelNotification: false,
        ),
      ],
    );

    final body = isAutoPaused
        ? 'Ride auto-paused (stationary)'
        : (isPaused ? 'Ride paused' : 'Tracking your active ride...');

    try {
      await _plugin.show(
        _notifId,
        'SwiftRide Live',
        body,
        NotificationDetails(android: androidDetails),
      );
    } catch (e) {
      debugPrint('⚠️ Notification show skipped: $e');
    }
  }

  Future<void> showServiceReminder({
    required String title,
    required String body,
  }) async {
    const androidDetails = AndroidNotificationDetails(
      _serviceChannelId,
      _serviceChannelName,
      channelDescription: 'Daily batched maintenance & bike care reminders',
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
    );
    try {
      await _plugin.show(
        _serviceNotifId,
        title,
        body,
        const NotificationDetails(android: androidDetails),
      );
    } catch (e) {
      debugPrint('⚠️ Service reminder notification skipped: $e');
    }
  }

  Future<void> dismiss() async {
    try {
      await _plugin.cancel(_notifId);
    } catch (e) {
      debugPrint('⚠️ Notification dismiss skipped: $e');
    }
  }
}
