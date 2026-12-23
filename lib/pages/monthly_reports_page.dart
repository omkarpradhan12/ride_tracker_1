import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../services/monthly_report_service.dart';
import '../theme/app_theme.dart';
import '../utils/json_file_picker.dart';

typedef RideDetailsBuilder = Widget Function(Map<String, dynamic> rideData);

class MonthlyReportsPage extends StatefulWidget {
  final RideDetailsBuilder rideDetailsBuilder;
  final VoidCallback? onRidesRestored;

  const MonthlyReportsPage({
    super.key,
    required this.rideDetailsBuilder,
    this.onRidesRestored,
  });

  @override
  State<MonthlyReportsPage> createState() => _MonthlyReportsPageState();
}

class _MonthlyReportsPageState extends State<MonthlyReportsPage> {
  List<File> _reports = [];
  bool _loading = true;
  bool _autoExportEnabled = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final enabled = await MonthlyReportService.instance.isAutoExportEnabled();
    final files = await MonthlyReportService.instance.getAvailableReports();
    if (!mounted) return;
    setState(() {
      _autoExportEnabled = enabled;
      _reports = files;
      _loading = false;
    });
  }

  Future<void> _runManualCheck() async {
    final outcome = await MonthlyReportService.instance.runAutoExportIfNeeded();
    await _load();
    if (!mounted) return;
    if (outcome.didExport) {
      widget.onRidesRestored?.call();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Exported ${outcome.exportedRideCount} ride(s) for ${outcome.exportedMonthLabels.join(", ")}',
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No completed previous-month rides to export'),
        ),
      );
    }
  }

  Future<void> _pickAndLoadExternalReport() async {
    final picked = await JsonFilePicker.pickJsonFile();
    if (picked == null) return;

    final imported = await MonthlyReportService.instance.importExternalReport(
      picked.file,
      picked.displayName,
    );
    if (!mounted) return;
    if (imported == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Selected JSON does not appear to be a SwiftRide report.'),
        ),
      );
      return;
    }

    await _load();
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MonthlyReportDetailPage(
          reportFile: imported,
          rideDetailsBuilder: widget.rideDetailsBuilder,
          onRestored: widget.onRidesRestored,
        ),
      ),
    );
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text(
          'MONTHLY REPORTS',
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
            icon: const Icon(Icons.file_open_outlined, color: Colors.cyan),
            tooltip: 'Load .json report from device',
            onPressed: _pickAndLoadExternalReport,
          ),
          IconButton(
            icon: Icon(Icons.sync, color: SwiftTheme.accent),
            tooltip: 'Export completed past months now',
            onPressed: _runManualCheck,
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
        children: [
          Container(
            margin: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            decoration: BoxDecoration(
              color: const Color(0xFF1A1A1A),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white10),
            ),
            child: SwitchListTile(
              activeThumbColor: SwiftTheme.accent,
              title: const Text(
                'Auto-export every new month',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: const Text(
                'Exports prior month rides & fuel summary as JSON to Downloads and clears active Ride Logs.',
                style: TextStyle(color: Colors.white54, fontSize: 11),
              ),
              value: _autoExportEnabled,
              onChanged: (value) async {
                await MonthlyReportService.instance.setAutoExportEnabled(value);
                if (!mounted) return;
                setState(() => _autoExportEnabled = value);
              },
            ),
          ),
          Expanded(
            child: _loading
                ? Center(
                    child:
                        CircularProgressIndicator(color: SwiftTheme.accent),
                  )
                : _reports.isEmpty
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'No monthly JSON reports found yet.\nReports are generated automatically when a new month starts.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white38, fontSize: 13),
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                        itemCount: _reports.length,
                        itemBuilder: (context, index) =>
                            _buildReportCard(_reports[index]),
                      ),
          ),
        ],
        ),
      ),
    );
  }

  Widget _buildReportCard(File file) {
    final fileName = file.path.split(Platform.pathSeparator).last;
    final sizeKb = (file.lengthSync() / 1024).toStringAsFixed(1);
    final modified =
        DateFormat('MMM dd, yyyy • hh:mm a').format(file.statSync().modified);

    return GestureDetector(
      onTap: () async {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => MonthlyReportDetailPage(
              reportFile: file,
              rideDetailsBuilder: widget.rideDetailsBuilder,
              onRestored: widget.onRidesRestored,
            ),
          ),
        );
        _load();
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF1A1A1A),
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: Colors.white10),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: SwiftTheme.accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                Icons.summarize_outlined,
                color: SwiftTheme.accent,
                size: 22,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    fileName,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$modified • $sizeKb KB',
                    style: const TextStyle(color: Colors.white54, fontSize: 11),
                  ),
                ],
              ),
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert, color: Colors.white54),
              color: const Color(0xFF2A2A2A),
              onSelected: (value) async {
                if (value == 'share') {
                  await Share.shareXFiles(
                    [XFile(file.path)],
                    subject: 'SwiftRide Monthly Report — $fileName',
                  );
                } else if (value == 'restore') {
                  final count = await MonthlyReportService.instance
                      .restoreReportRidesToApp(file);
                  widget.onRidesRestored?.call();
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Loaded $count ride(s) back into Ride Logs'),
                    ),
                  );
                } else if (value == 'delete') {
                  await MonthlyReportService.instance.deleteReport(file);
                  _load();
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'restore',
                  child: Row(
                    children: [
                      Icon(Icons.restore, color: Colors.cyan, size: 18),
                      SizedBox(width: 10),
                      Text('Load into Ride Logs',
                          style: TextStyle(color: Colors.white)),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'share',
                  child: Row(
                    children: [
                      Icon(Icons.share, color: SwiftTheme.accent, size: 18),
                      const SizedBox(width: 10),
                      const Text('Share JSON',
                          style: TextStyle(color: Colors.white)),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'delete',
                  child: Row(
                    children: [
                      Icon(Icons.delete_outline,
                          color: Colors.redAccent, size: 18),
                      SizedBox(width: 10),
                      Text('Delete', style: TextStyle(color: Colors.redAccent)),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class MonthlyReportDetailPage extends StatefulWidget {
  final File reportFile;
  final RideDetailsBuilder rideDetailsBuilder;
  final VoidCallback? onRestored;

  const MonthlyReportDetailPage({
    super.key,
    required this.reportFile,
    required this.rideDetailsBuilder,
    this.onRestored,
  });

  @override
  State<MonthlyReportDetailPage> createState() =>
      _MonthlyReportDetailPageState();
}

class _MonthlyReportDetailPageState extends State<MonthlyReportDetailPage> {
  Map<String, dynamic>? _report;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadReport();
  }

  Future<void> _loadReport() async {
    final data = await MonthlyReportService.instance.readReport(widget.reportFile);
    if (!mounted) return;
    setState(() {
      _report = data;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final summary = (_report?['summary'] as Map?)?.cast<String, dynamic>() ?? {};
    final rides = (_report?['rides'] as List<dynamic>?) ?? const [];
    final fills = (_report?['fuel_fills'] as List<dynamic>?) ?? const [];
    final title =
        (_report?['monthLabel'] as String?)?.toUpperCase() ?? 'MONTHLY REPORT';

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(
          title,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
        ),
        backgroundColor: const Color(0xFF121212),
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.restore, color: Colors.cyan),
            tooltip: 'Load rides back into Ride Logs',
            onPressed: () async {
              final count = await MonthlyReportService.instance
                  .restoreReportRidesToApp(widget.reportFile);
              widget.onRestored?.call();
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Loaded $count ride(s) back into Ride Logs'),
                ),
              );
            },
          ),
          IconButton(
            icon: Icon(Icons.share, color: SwiftTheme.accent),
            tooltip: 'Share JSON Report',
            onPressed: () => Share.shareXFiles([XFile(widget.reportFile.path)]),
          ),
        ],
      ),
      body: _loading
          ? Center(
              child: CircularProgressIndicator(color: SwiftTheme.accent),
            )
          : _report == null
              ? const Center(
                  child: Text(
                    'Failed to read report file.',
                    style: TextStyle(color: Colors.white38),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _buildSummaryCard(summary),
                    if (fills.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      Text(
                        'FUEL REFILLS',
                        style: TextStyle(
                          color: SwiftTheme.accent,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.5,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ...fills.map((f) => _buildFuelSummaryRow(f)),
                    ],
                    const SizedBox(height: 20),
                    Text(
                      'RIDES (${rides.length})',
                      style: TextStyle(
                        color: SwiftTheme.accent,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (rides.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 20),
                        child: Text(
                          'No rides recorded in this report.',
                          style: TextStyle(color: Colors.white38),
                        ),
                      )
                    else
                      ...rides.map((r) => _buildRideRow(r)),
                  ],
                ),
    );
  }

  Widget _buildSummaryCard(Map<String, dynamic> summary) {
    final ridesCount = summary['rideCount'] ?? 0;
    final distKm =
        ((summary['totalDistanceKm'] as num?)?.toDouble() ?? 0.0)
            .toStringAsFixed(2);
    final topSpeed =
        ((summary['topSpeedKmH'] as num?)?.toDouble() ?? 0.0)
            .toStringAsFixed(1);
    final avgMileage =
        ((summary['averageMileageKmL'] as num?)?.toDouble() ?? 0.0)
            .toStringAsFixed(1);
    final fuelCost =
        ((summary['totalFuelCostInr'] as num?)?.toDouble() ?? 0.0)
            .toStringAsFixed(0);
    final fuelLiters =
        ((summary['totalFuelLiters'] as num?)?.toDouble() ?? 0.0)
            .toStringAsFixed(2);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1A1A),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: SwiftTheme.accent.withValues(alpha: 0.25)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              _metricTile('RIDES', '$ridesCount'),
              _metricTile('DISTANCE', '$distKm KM'),
              _metricTile('TOP SPEED', '$topSpeed KM/H'),
            ],
          ),
          const SizedBox(height: 14),
          Container(height: 0.5, color: Colors.white12),
          const SizedBox(height: 14),
          Row(
            children: [
              _metricTile('FUEL', '$fuelLiters L'),
              _metricTile('FUEL COST', '₹$fuelCost'),
              _metricTile('AVG MILEAGE', '$avgMileage KM/L'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _metricTile(String label, String value) {
    return Expanded(
      child: Column(
        children: [
          Text(
            label,
            style: const TextStyle(color: Colors.white54, fontSize: 10),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFuelSummaryRow(dynamic raw) {
    if (raw is! Map) return const SizedBox.shrink();
    final date = DateTime.tryParse((raw['date'] ?? '') as String);
    final liters = ((raw['liters'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2);
    final cost = ((raw['costInr'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(0);
    final mileage = (raw['mileage'] as num?)?.toDouble();

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF141414),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            date != null ? DateFormat('MMM dd, yyyy').format(date) : 'Refuel',
            style: const TextStyle(color: Colors.white, fontSize: 13),
          ),
          Text(
            '${liters}L • ₹$cost',
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
          Text(
            mileage != null ? '${mileage.toStringAsFixed(1)} KM/L' : '—',
            style: const TextStyle(
              color: Colors.greenAccent,
              fontSize: 12,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRideRow(dynamic raw) {
    if (raw is! Map) return const SizedBox.shrink();
    final ride = Map<String, dynamic>.from(raw);
    final rawDate = (ride['date'] ?? ride['startTime'] ?? '') as String;
    final parsedDate = DateTime.tryParse(rawDate);
    final distMeters =
        ((ride['distance'] ?? ride['totalDistance']) as num?)?.toDouble() ??
            0.0;
    final duration = (ride['duration'] as String?) ?? '00:00:00';
    final name = ride['name'] as String?;

    return GestureDetector(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => widget.rideDetailsBuilder(ride)),
      ),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF1A1A1A),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (name != null && name.isNotEmpty)
                    Text(
                      name.toUpperCase(),
                      style: TextStyle(
                        color: SwiftTheme.accent,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  Text(
                    parsedDate != null
                        ? DateFormat('yyyy-MM-dd • hh:mm a').format(parsedDate)
                        : rawDate,
                    style: const TextStyle(color: Colors.grey, fontSize: 11),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Text(
                        '${(distMeters / 1000).toStringAsFixed(2)} KM',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        duration,
                        style: TextStyle(
                          color: SwiftTheme.accent,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: Colors.white38),
          ],
        ),
      ),
    );
  }
}
