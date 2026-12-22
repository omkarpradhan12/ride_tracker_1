import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/speed_settings.dart';
import '../theme/app_theme.dart';

enum AccentPreset {
  electricCyan('Electric Cyan', Color(0xFF00D2FF)),
  racingCrimson('Racing Crimson', Color(0xFFFF453A)),
  voltMint('Volt Mint', Color(0xFF00E676)),
  royalCobalt('Royal Cobalt', Color(0xFF448AFF)),
  trackViolet('Track Violet', Color(0xFFB388FF)),
  emberCoral('Ember Coral', Color(0xFFFF6E40));

  final String label;
  final Color color;
  const AccentPreset(this.label, this.color);

  static AccentPreset fromKey(String? key) {
    return AccentPreset.values.firstWhere(
      (e) => e.name == key,
      orElse: () => AccentPreset.electricCyan,
    );
  }
}

enum MapLayerStyle {
  dark('Dark Cockpit'),
  osm('Standard OSM'),
  terrain('Terrain Topo');

  final String label;
  const MapLayerStyle(this.label);

  static MapLayerStyle fromKey(String? key) {
    return MapLayerStyle.values.firstWhere(
      (e) => e.name == key,
      orElse: () => MapLayerStyle.dark,
    );
  }
}

class SettingsService extends ChangeNotifier {
  static const String _keySpeedSettings = 'speed_settings';
  static const String _keyAutoPauseEnabled = 'auto_pause_enabled';
  static const String _keyAutoPauseMinutes = 'auto_pause_minutes';
  static const String _keyMapLayerStyle = 'map_layer_style';
  static const String _keyAccentPreset = 'accent_preset';
  static const String _keyAutoBundleEnabled = 'auto_bundle_commutes_enabled';
  static const String _keyAutoBundleTimeWindow =
      'auto_bundle_commutes_time_window';

  List<SpeedRange> _ranges = [];
  bool _autoPauseEnabled = true;
  int _autoPauseMinutes = 10;
  MapLayerStyle _mapLayerStyle = MapLayerStyle.dark;
  AccentPreset _accentPreset = AccentPreset.electricCyan;
  bool _autoBundleEnabled = true;
  bool _autoBundleTimeWindow = false;

  List<SpeedRange> get ranges => List.unmodifiable(_ranges);
  bool get autoPauseEnabled => _autoPauseEnabled;
  int get autoPauseMinutes => _autoPauseMinutes;
  MapLayerStyle get mapLayerStyle => _mapLayerStyle;
  AccentPreset get accentPreset => _accentPreset;
  bool get autoBundleEnabled => _autoBundleEnabled;
  bool get autoBundleTimeWindow => _autoBundleTimeWindow;

  SettingsService._();
  static final SettingsService instance = SettingsService._();

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final String? encoded = prefs.getString(_keySpeedSettings);
    _autoPauseEnabled = prefs.getBool(_keyAutoPauseEnabled) ?? true;
    _autoPauseMinutes = prefs.getInt(_keyAutoPauseMinutes) ?? 10;
    _mapLayerStyle = MapLayerStyle.fromKey(prefs.getString(_keyMapLayerStyle));
    _accentPreset = AccentPreset.fromKey(prefs.getString(_keyAccentPreset));
    _autoBundleEnabled = prefs.getBool(_keyAutoBundleEnabled) ?? true;
    _autoBundleTimeWindow = prefs.getBool(_keyAutoBundleTimeWindow) ?? false;
    SwiftTheme.setAccent(_accentPreset.color);

    if (encoded != null) {
      try {
        final List<dynamic> decoded = jsonDecode(encoded);
        _ranges = decoded.map((item) => SpeedRange.fromJson(item)).toList();
      } catch (e) {
        debugPrint('❌ Error loading speed settings: $e');
        _loadDefaults();
      }
    } else {
      _loadDefaults();
    }
    notifyListeners();
  }

  Future<void> setAccentPreset(AccentPreset preset) async {
    _accentPreset = preset;
    SwiftTheme.setAccent(preset.color);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyAccentPreset, preset.name);
    notifyListeners();
  }

  Future<void> setAutoBundleSettings({
    required bool enabled,
    required bool respectTimeWindow,
  }) async {
    _autoBundleEnabled = enabled;
    _autoBundleTimeWindow = respectTimeWindow;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyAutoBundleEnabled, enabled);
    await prefs.setBool(_keyAutoBundleTimeWindow, respectTimeWindow);
    notifyListeners();
  }

  Future<void> setAutoPauseSettings({
    required bool enabled,
    required int minutes,
  }) async {
    _autoPauseEnabled = enabled;
    _autoPauseMinutes = minutes.clamp(1, 120);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyAutoPauseEnabled, _autoPauseEnabled);
    await prefs.setInt(_keyAutoPauseMinutes, _autoPauseMinutes);
    notifyListeners();
  }

  Future<void> setMapLayerStyle(MapLayerStyle style) async {
    _mapLayerStyle = style;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyMapLayerStyle, style.name);
    notifyListeners();
  }

  void _loadDefaults() {
    _ranges = [
      SpeedRange(threshold: 30.0, color: const Color(0xFFFFD700)), // Gold
      SpeedRange(threshold: 55.0, color: const Color(0xFF4CAF50)), // Green
      SpeedRange(threshold: 75.0, color: const Color(0xFFFF8C00)), // Dark Orange
      SpeedRange(threshold: 999.0, color: const Color(0xFFE60000)), // Red (Aggressive)
    ];
  }

  Future<void> saveRanges(List<SpeedRange> newRanges) async {
    _ranges = newRanges;
    final prefs = await SharedPreferences.getInstance();
    final String encoded = jsonEncode(_ranges.map((r) => r.toJson()).toList());
    await prefs.setString(_keySpeedSettings, encoded);
    notifyListeners();
  }

  Color getColorForSpeed(double speedKmH) {
    for (final range in _ranges) {
      if (speedKmH <= range.threshold) {
        return range.color;
      }
    }
    return _ranges.isNotEmpty ? _ranges.last.color : Colors.grey;
  }
}
