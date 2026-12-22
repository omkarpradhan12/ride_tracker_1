import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';

import '../models/speed_settings.dart';
import '../services/ride_merge_service.dart';
import '../services/ride_service.dart';
import '../services/settings_service.dart';
import '../theme/app_theme.dart';
import '../utils/json_file_picker.dart';
import 'monthly_reports_page.dart';
import 'ride_details_page.dart';

class SettingsPage extends StatefulWidget {
  final VoidCallback? onRidesChanged;
  const SettingsPage({super.key, this.onRidesChanged});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late List<SpeedRange> _tempRanges;
  late List<TextEditingController> _thresholdControllers;
  late bool _autoPauseEnabled;
  late int _autoPauseMinutes;
  late MapLayerStyle _mapLayerStyle;
  late AccentPreset _accentPreset;
  late bool _autoBundleEnabled;
  late bool _autoBundleTimeWindow;
  late final StreamController<String> _statusStreamController =
      StreamController<String>.broadcast();

  Stream<String> get _statusStream => _statusStreamController.stream;

  @override
  void initState() {
    super.initState();
    _tempRanges = List.from(SettingsService.instance.ranges);
    _autoPauseEnabled = SettingsService.instance.autoPauseEnabled;
    _autoPauseMinutes = SettingsService.instance.autoPauseMinutes;
    _mapLayerStyle = SettingsService.instance.mapLayerStyle;
    _accentPreset = SettingsService.instance.accentPreset;
    _autoBundleEnabled = SettingsService.instance.autoBundleEnabled;
    _autoBundleTimeWindow = SettingsService.instance.autoBundleTimeWindow;
    _rebuildControllers();
  }

  void _rebuildControllers() {
    _thresholdControllers = _tempRanges
        .map(
          (r) => TextEditingController(text: r.threshold.toInt().toString()),
        )
        .toList();
  }

  void _disposeControllers() {
    for (final c in _thresholdControllers) {
      c.dispose();
    }
    _thresholdControllers.clear();
  }

  void _pickColor(int index) {
    showDialog(
      context: context,
      builder: (context) {
        Color color = _tempRanges[index].color;
        return AlertDialog(
          backgroundColor: const Color(0xFF1E1E1E),
          title:
              const Text("Pick Color", style: TextStyle(color: Colors.white)),
          content: SingleChildScrollView(
            child: ColorPicker(
              pickerColor: color,
              onColorChanged: (c) => color = c,
              enableAlpha: false,
              displayThumbColor: true,
              pickerAreaHeightPercent: 0.7,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text(
                "Cancel",
                style: TextStyle(color: Colors.white24),
              ),
            ),
            ElevatedButton(
              onPressed: () {
                setState(() {
                  _tempRanges[index] = SpeedRange(
                    threshold: _tempRanges[index].threshold,
                    color: color,
                  );
                });
                Navigator.pop(context);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: SwiftTheme.accent,
              ),
              child: const Text(
                "Select",
                style: TextStyle(color: Colors.black),
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text(
          "SETTINGS",
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.bold,
            letterSpacing: 2,
          ),
        ),
        backgroundColor: const Color(0xFF121212),
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: "Reset speed colors to defaults",
            onPressed: () {
              setState(() {
                _disposeControllers();
                _tempRanges = [
                  SpeedRange(threshold: 30.0, color: const Color(0xFFFFD700)),
                  SpeedRange(threshold: 55.0, color: const Color(0xFF4CAF50)),
                  SpeedRange(threshold: 75.0, color: const Color(0xFFFF8C00)),
                  SpeedRange(threshold: 999.0, color: const Color(0xFFE60000)),
                ];
                _rebuildControllers();
              });
            },
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _addThreshold,
        backgroundColor: SwiftTheme.accent,
        child: const Icon(Icons.add, color: Colors.black),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            "COCKPIT & MAP",
            style: TextStyle(
              color: SwiftTheme.accent,
              fontSize: 13,
              fontWeight: FontWeight.bold,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 10),
          _buildAccentThemeCard(),
          const SizedBox(height: 12),
          _buildMapStyleCard(),
          const SizedBox(height: 12),
          _buildAutoPauseCard(),
          const SizedBox(height: 12),
          _buildAutoBundleCard(),
          const SizedBox(height: 28),
          Text(
            "SPEED COLOR SETTINGS",
            style: TextStyle(
              color: SwiftTheme.accent,
              fontSize: 13,
              fontWeight: FontWeight.bold,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            "Configure how the ride path is colored based on your speed.",
            style: TextStyle(color: Colors.white54, fontSize: 13),
          ),
          const SizedBox(height: 18),
          ..._tempRanges.asMap().entries.map((entry) {
            final i = entry.key;
            final r = entry.value;
            final isLast = i == _tempRanges.length - 1;

            return Container(
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF1E1E1E),
                borderRadius: BorderRadius.circular(15),
              ),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () => _pickColor(i),
                    child: Container(
                      width: 45,
                      height: 45,
                      decoration: BoxDecoration(
                        color: r.color,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                      child: const Icon(
                        Icons.colorize,
                        color: Colors.black26,
                        size: 20,
                      ),
                    ),
                  ),
                  const SizedBox(width: 20),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isLast ? "SPEED ABOVE" : "UP TO SPEED",
                          style: const TextStyle(
                            color: Colors.grey,
                            fontSize: 10,
                          ),
                        ),
                        if (isLast)
                          Text(
                            "${_tempRanges[i - 1].threshold.toInt()} KM/H +",
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          )
                        else
                          Row(
                            children: [
                              SizedBox(
                                width: 60,
                                child: TextField(
                                  keyboardType: TextInputType.number,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                  ),
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    border: InputBorder.none,
                                  ),
                                  controller: _thresholdControllers[i],
                                  onChanged: (val) {
                                    final d = double.tryParse(val);
                                    if (d != null) {
                                      setState(() {
                                        _tempRanges[i] = SpeedRange(
                                          threshold: d,
                                          color: r.color,
                                        );
                                      });
                                    }
                                  },
                                ),
                              ),
                              const Text(
                                "KM/H",
                                style: TextStyle(
                                  color: Colors.white24,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                  if (!isLast && _tempRanges.length > 2)
                    IconButton(
                      icon: const Icon(
                        Icons.delete_outline,
                        color: Colors.redAccent,
                        size: 20,
                      ),
                      onPressed: () => _removeThreshold(i),
                    ),
                ],
              ),
            );
          }),
          const SizedBox(height: 12),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: SwiftTheme.accent,
              minimumSize: const Size(double.infinity, 55),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
              ),
            ),
            onPressed: () async {
              for (int i = 0; i < _tempRanges.length - 2; i++) {
                if (_tempRanges[i].threshold >= _tempRanges[i + 1].threshold) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text("Speed ranges must be in increasing order"),
                    ),
                  );
                  return;
                }
              }
              await SettingsService.instance.saveRanges(_tempRanges);
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text("Settings saved successfully")),
              );
            },
            child: const Text(
              "SAVE SETTINGS",
              style: TextStyle(
                color: Colors.black,
                fontWeight: FontWeight.bold,
                letterSpacing: 1,
              ),
            ),
          ),
          const SizedBox(height: 36),
          const Divider(color: Colors.white24, height: 32),
          const SizedBox(height: 16),
          Text(
            "RIDE DATA BACKUP & RESTORE",
            style: TextStyle(
              color: SwiftTheme.accent,
              fontSize: 13,
              fontWeight: FontWeight.bold,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            "Save all your ride logs to Downloads folder as a backup. Useful before reinstalling the app.",
            style: TextStyle(color: Colors.white54, fontSize: 12),
          ),
          const SizedBox(height: 20),
          _buildBackupRestoreSection(),
          const SizedBox(height: 40),
        ],
      ),
    );
  }

  Widget _buildAccentThemeCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: SwiftTheme.cardDecoration(color: SwiftTheme.surfaceCard),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            "Cockpit accent color",
            style: TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            "Choose a riding highlight palette across Live, Logs, Petrol & Garage.",
            style: TextStyle(color: Colors.white54, fontSize: 11),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ...AccentPreset.values.map((preset) {
                final hasCustom = SettingsService.instance.hasCustomAccent;
                final selected = !hasCustom && _accentPreset == preset;
                return GestureDetector(
                  onTap: () async {
                    setState(() => _accentPreset = preset);
                    await SettingsService.instance.setAccentPreset(preset);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? preset.color.withValues(alpha: 0.2)
                          : Colors.white.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: selected ? preset.color : Colors.white12,
                        width: selected ? 1.5 : 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: preset.color,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          preset.label,
                          style: TextStyle(
                            color: selected ? preset.color : Colors.white70,
                            fontSize: 12,
                            fontWeight:
                                selected ? FontWeight.bold : FontWeight.normal,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
              GestureDetector(
                onTap: _pickCustomAccentColor,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: SettingsService.instance.hasCustomAccent
                        ? SwiftTheme.accent.withValues(alpha: 0.2)
                        : Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: SettingsService.instance.hasCustomAccent
                          ? SwiftTheme.accent
                          : Colors.white12,
                      width: SettingsService.instance.hasCustomAccent ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.palette_outlined,
                        size: 14,
                        color: SettingsService.instance.hasCustomAccent
                            ? SwiftTheme.accent
                            : Colors.white70,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Custom',
                        style: TextStyle(
                          color: SettingsService.instance.hasCustomAccent
                              ? SwiftTheme.accent
                              : Colors.white70,
                          fontSize: 12,
                          fontWeight: SettingsService.instance.hasCustomAccent
                              ? FontWeight.bold
                              : FontWeight.normal,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _pickCustomAccentColor() async {
    Color picked = SwiftTheme.accent;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: SwiftTheme.surfaceElevated,
        title: const Text(
          'Pick Custom Accent',
          style: TextStyle(color: Colors.white),
        ),
        content: SingleChildScrollView(
          child: ColorPicker(
            pickerColor: picked,
            onColorChanged: (c) => picked = c,
            enableAlpha: false,
            displayThumbColor: true,
            pickerAreaHeightPercent: 0.7,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: SwiftTheme.accent),
            onPressed: () async {
              await SettingsService.instance.setCustomAccentColor(picked);
              if (mounted) setState(() {});
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Apply', style: TextStyle(color: Colors.black)),
          ),
        ],
      ),
    );
  }

  Widget _buildMapStyleCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: SwiftTheme.cardDecoration(color: SwiftTheme.surfaceCard),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            "Default map style",
            style: TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            "Switch between Dark Cockpit, Standard OSM, or OpenTopoMap Terrain relief.",
            style: TextStyle(color: Colors.white54, fontSize: 11),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: MapLayerStyle.values.map((style) {
              final selected = _mapLayerStyle == style;
              return ChoiceChip(
                label: Text(style.label),
                selected: selected,
                selectedColor: SwiftTheme.accent,
                backgroundColor: Colors.white10,
                labelStyle: TextStyle(
                  color: selected ? Colors.black : Colors.white70,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
                onSelected: (_) async {
                  setState(() => _mapLayerStyle = style);
                  await SettingsService.instance.setMapLayerStyle(style);
                },
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildAutoPauseCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1E1E),
        borderRadius: BorderRadius.circular(15),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            activeThumbColor: SwiftTheme.accent,
            title: const Text(
              "Auto-pause when stationary",
              style: TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            subtitle: const Text(
              "Pauses tracking after sitting in one spot and auto-resumes when you move again.",
              style: TextStyle(color: Colors.white54, fontSize: 11),
            ),
            value: _autoPauseEnabled,
            onChanged: (val) async {
              setState(() => _autoPauseEnabled = val);
              await SettingsService.instance.setAutoPauseSettings(
                enabled: val,
                minutes: _autoPauseMinutes,
              );
            },
          ),
          if (_autoPauseEnabled) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                const Text(
                  "Idle timeout:",
                  style: TextStyle(color: Colors.white70, fontSize: 12),
                ),
                const SizedBox(width: 10),
                ...[5, 10, 15].map((mins) {
                  final selected = _autoPauseMinutes == mins;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text("${mins}m"),
                      selected: selected,
                      selectedColor: SwiftTheme.accent,
                      backgroundColor: Colors.white10,
                      labelStyle: TextStyle(
                        color: selected ? Colors.black : Colors.white70,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                      onSelected: (_) async {
                        setState(() => _autoPauseMinutes = mins);
                        await SettingsService.instance.setAutoPauseSettings(
                          enabled: _autoPauseEnabled,
                          minutes: mins,
                        );
                      },
                    ),
                  );
                }),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAutoBundleCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: SwiftTheme.cardDecoration(color: SwiftTheme.surfaceCard),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            activeThumbColor: SwiftTheme.accent,
            title: const Text(
              "Auto-superimpose commutes (every 10 days)",
              style: TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            subtitle: const Text(
              "Bundles 3+ unnamed rides with matching start/end GPS & distance into a Commute Stack.",
              style: TextStyle(color: Colors.white54, fontSize: 11),
            ),
            value: _autoBundleEnabled,
            onChanged: (val) async {
              setState(() => _autoBundleEnabled = val);
              await SettingsService.instance.setAutoBundleSettings(
                enabled: val,
                respectTimeWindow: _autoBundleTimeWindow,
              );
            },
          ),
          if (_autoBundleEnabled)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              activeThumbColor: SwiftTheme.accent,
              title: const Text(
                "Match ride start time (±90 min)",
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              subtitle: const Text(
                "Separates morning vs evening rides on similar loops.",
                style: TextStyle(color: Colors.white54, fontSize: 11),
              ),
              value: _autoBundleTimeWindow,
              onChanged: (val) async {
                setState(() => _autoBundleTimeWindow = val);
                await SettingsService.instance.setAutoBundleSettings(
                  enabled: _autoBundleEnabled,
                  respectTimeWindow: val,
                );
              },
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: SwiftTheme.accent,
              side: BorderSide(color: SwiftTheme.borderAccent),
              minimumSize: const Size(double.infinity, 44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: _bundleExistingCommutesNow,
            icon: const Icon(Icons.layers, size: 18),
            label: const Text(
              "BUNDLE MATCHING COMMUTES NOW",
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _bundleExistingCommutesNow() async {
    final groups = await RideMergeService.instance.previewAutoBundleCandidates(
      respectTimeWindow: _autoBundleTimeWindow,
    );
    if (!mounted) return;
    if (groups.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No matching commute clusters (3+ similar rides) found yet.',
          ),
        ),
      );
      return;
    }

    final totalRides = groups.fold<int>(0, (s, g) => s + g.rides.length);
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: SwiftTheme.surfaceElevated,
        title: const Text(
          'Bundle Existing Commutes?',
          style: TextStyle(color: Colors.white),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Found ${groups.length} commute cluster(s) covering $totalRides ride(s):',
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 10),
            ...groups.map(
              (g) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '• ${g.suggestedName} (+${g.rides.length} runs)',
                  style: TextStyle(
                    color: SwiftTheme.accent,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('CANCEL', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: SwiftTheme.accent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'BUNDLE',
              style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );

    if (confirm == true) {
      final res = await RideMergeService.instance.bundleSimilarRides(
        respectTimeWindow: _autoBundleTimeWindow,
        recordAutoRunTimestamp: true,
      );
      widget.onRidesChanged?.call();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Bundled ${res.ridesBundled} ride(s) into ${res.stacksCreated + res.stacksUpdated} commute stack(s).',
          ),
        ),
      );
    }
  }

  Widget _buildBackupRestoreSection() {
    return Column(
      children: [
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: SwiftTheme.accent,
            minimumSize: const Size(double.infinity, 50),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => MonthlyReportsPage(
                  rideDetailsBuilder: (rideData) =>
                      RideDetailsPage(rideData: rideData),
                  onRidesRestored: widget.onRidesChanged,
                ),
              ),
            );
          },
          icon: const Icon(Icons.summarize_outlined, color: Colors.black),
          label: const Text(
            "MONTHLY REPORTS & AUTO-EXPORT",
            style: TextStyle(
              color: Colors.black,
              fontWeight: FontWeight.bold,
              letterSpacing: 1,
            ),
          ),
        ),
        const SizedBox(height: 12),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.greenAccent,
            minimumSize: const Size(double.infinity, 50),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          onPressed: _createBackup,
          icon: const Icon(Icons.cloud_download, color: Colors.black),
          label: const Text(
            "CREATE BACKUP",
            style: TextStyle(
              color: Colors.black,
              fontWeight: FontWeight.bold,
              letterSpacing: 1,
            ),
          ),
        ),
        const SizedBox(height: 12),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.cyan,
            minimumSize: const Size(double.infinity, 50),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          onPressed: _restoreFromBackup,
          icon: const Icon(Icons.cloud_upload, color: Colors.black),
          label: const Text(
            "RESTORE FROM BACKUP",
            style: TextStyle(
              color: Colors.black,
              fontWeight: FontWeight.bold,
              letterSpacing: 1,
            ),
          ),
        ),
        const SizedBox(height: 16),
        StreamBuilder<String>(
          stream: _statusStream,
          initialData: 'Ready for backup/restore',
          builder: (context, snapshot) {
            return Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.1),
                ),
              ),
              child: Text(
                snapshot.data ?? 'Ready',
                style: const TextStyle(color: Colors.white70, fontSize: 12),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            );
          },
        ),
      ],
    );
  }

  Future<void> _createBackup() async {
    final status = await RideService.instance.createBackup();
    _statusStreamController.add(status);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(status),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> _restoreFromBackup() async {
    final backupFiles = await RideService.instance.getAvailableBackupFiles();
    if (!mounted) return;

    showDialog(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: const Color(0xFF1A1A1A),
          title: const Text(
            "RESTORE FROM BACKUP",
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.cyan,
                    foregroundColor: Colors.black,
                    minimumSize: const Size(double.infinity, 46),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.folder_open),
                  label: const Text(
                    "BROWSE DEVICE (.JSON)",
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  onPressed: () async {
                    Navigator.pop(dialogContext);
                    final picked = await JsonFilePicker.pickJsonFile();
                    if (picked == null || !mounted) return;
                    await _confirmAndRestoreFile(
                      picked.file,
                      displayName: picked.displayName,
                    );
                  },
                ),
                const SizedBox(height: 14),
                if (backupFiles.isEmpty)
                  const Text(
                    "No app-owned backups visible directly in Downloads. Use Browse Device above to pick any backup .json file.",
                    style: TextStyle(color: Colors.white54, fontSize: 12),
                  )
                else ...[
                  const Text(
                    "RECENT IN DOWNLOADS",
                    style: TextStyle(
                      color: Colors.white38,
                      fontSize: 10,
                      letterSpacing: 1,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ...backupFiles.map((file) {
                    final fileName = file.path.split(Platform.pathSeparator).last;
                    final fileSize = file.lengthSync();
                    final fileSizeMB =
                        (fileSize / (1024 * 1024)).toStringAsFixed(2);
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        fileName,
                        style:
                            const TextStyle(color: Colors.white, fontSize: 12),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '$fileSizeMB MB',
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 11,
                        ),
                      ),
                      onTap: () async {
                        Navigator.pop(dialogContext);
                        await _confirmAndRestoreFile(
                          file,
                          displayName: fileName,
                        );
                      },
                    );
                  }),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text("CLOSE"),
            ),
          ],
        );
      },
    );
  }

  Future<void> _confirmAndRestoreFile(
    File file, {
    required String displayName,
  }) async {
    if (!mounted) return;
    final confirmResult = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A1A),
        title: const Text(
          "Restore Backup?",
          style: TextStyle(color: Colors.white),
        ),
        content: Text(
          "Restore rides, archives, fuel logs, and mileage history from \"$displayName\"? Existing rides with the same timestamp won't be overwritten.",
          style: const TextStyle(color: Colors.white70, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text("CANCEL"),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.cyan),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              "RESTORE",
              style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );

    if (confirmResult == true) {
      final status = await RideService.instance.restoreFromBackup(file);
      _statusStreamController.add(status);
      widget.onRidesChanged?.call();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(status), duration: const Duration(seconds: 4)),
      );
    }
  }

  void _addThreshold() {
    setState(() {
      final lastIdx = _tempRanges.length - 1;
      final prevVal = _tempRanges[lastIdx - 1].threshold;
      final newVal = prevVal + 20.0;

      final newRange = SpeedRange(
        threshold: newVal,
        color: Colors.primaries[(_tempRanges.length * 3) % Colors.primaries.length],
      );
      _tempRanges.insert(lastIdx, newRange);
      _thresholdControllers.insert(
        lastIdx,
        TextEditingController(text: newVal.toInt().toString()),
      );
    });
  }

  void _removeThreshold(int index) {
    if (_tempRanges.length <= 2) return;
    setState(() {
      _tempRanges.removeAt(index);
      _thresholdControllers.removeAt(index).dispose();
    });
  }

  @override
  void dispose() {
    _disposeControllers();
    _statusStreamController.close();
    super.dispose();
  }
}
