import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'dart:ui' as ui;
import '../services/fuel_service.dart';
import '../services/settings_service.dart';
import '../models/fuel_fill.dart';
import '../theme/app_theme.dart';

class FuelDashboard extends StatefulWidget {
  final bool initiallyExpanded;
  const FuelDashboard({super.key, this.initiallyExpanded = false});

  @override
  State<FuelDashboard> createState() => _FuelDashboardState();
}

class _FuelDashboardState extends State<FuelDashboard> {
  late bool _expanded;

  @override
  void initState() {
    super.initState();
    _expanded = widget.initiallyExpanded;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        FuelService.instance,
        SettingsService.instance,
      ]),
      builder: (context, _) {
        final service = FuelService.instance;
        final fills = service.getCostTrendData();

        return Column(
          children: [
            _buildCollapseHeader(service, fills),
            if (service.isLoading)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: CircularProgressIndicator(color: SwiftTheme.accent),
              )
            else if (_expanded && fills.isNotEmpty) ...[
              const SizedBox(height: 16),
              _buildStatsGrid(service),
              const SizedBox(height: 16),
              _buildMileageChart(fills),
              const SizedBox(height: 16),
              _buildCostChart(fills),
              const SizedBox(height: 16),
              _buildEfficiencyMetrics(fills),
            ],
          ],
        );
      },
    );
  }

  Widget _buildCollapseHeader(FuelService service, List<FuelFill> fills) {
    final latestKilometers = service.latestDistanceSinceFillKm;
    final hasMetrics = fills.isNotEmpty && !service.isLoading;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: InkWell(
        onTap: hasMetrics ? () => setState(() => _expanded = !_expanded) : null,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFF1A1A1A),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white10),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text("Fuel Dashboard",
                        style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    Text(
                      hasMetrics ? "Tap to ${_expanded ? 'collapse' : 'expand'}" : "No fuel data yet",
                      style: const TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                    if (hasMetrics) ...[
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          _dashboardMetric("KM DRIVEN", latestKilometers.toStringAsFixed(1), "KM"),
                          const SizedBox(width: 12),
                          _dashboardMetric("MILEAGE", service.averageMileage.toStringAsFixed(1), "KM/L"),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              Icon(
                _expanded ? Icons.expand_less : Icons.expand_more,
                color: SwiftTheme.accent,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dashboardMetric(String label, String value, String unit) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: Colors.white54, fontSize: 10, letterSpacing: 1)),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(value,
                  style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(width: 4),
              Text(unit, style: TextStyle(color: SwiftTheme.accent, fontSize: 12)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatsGrid(FuelService service) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: const Color(0xFF1A1A1A),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white10),
        ),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _statCard("AVG MILEAGE", "${service.averageMileage.toStringAsFixed(1)} KM/L", Colors.greenAccent),
                const SizedBox(width: 12),
                _statCard("TOTAL COST", "₹${service.totalCostInr.toStringAsFixed(0)}", Colors.cyan),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _statCard("KM/RUPEE", service.averageKmPerRupee.toStringAsFixed(2), Colors.purpleAccent),
                const SizedBox(width: 12),
                _statCard("COST/100KM", "₹${service.averageCostPer100Km.toStringAsFixed(0)}", Colors.amberAccent),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _statCard(String label, String value, Color accentColor) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: accentColor.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: accentColor.withValues(alpha: 0.2)),
        ),
        child: Column(
          children: [
            Text(label, style: const TextStyle(color: Colors.white54, fontSize: 10, letterSpacing: 1)),
            const SizedBox(height: 6),
            Text(value,
                style: TextStyle(color: accentColor, fontSize: 16, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }

  Widget _buildMileageChart(List<FuelFill> fills) {
    final validFills = fills.where((f) => f.mileage != null && f.mileage! > 0).toList();
    if (validFills.isEmpty) return const SizedBox.shrink();

    final maxMileage = validFills.map((f) => f.mileage!).reduce((a, b) => a > b ? a : b);
    final minMileage = validFills.map((f) => f.mileage!).reduce((a, b) => a < b ? a : b);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: const Color(0xFF1A1A1A),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.greenAccent.withValues(alpha: 0.2)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text("Mileage Trend (KM/L)",
                style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            SizedBox(
              height: 180,
              child: _buildLineChart(validFills, (f) => f.mileage!, Colors.greenAccent, maxMileage, minMileage),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCostChart(List<FuelFill> fills) {
    final validFills =
        fills.where((f) => f.costPerLiter > 0).toList();
    if (validFills.isEmpty) return const SizedBox.shrink();

    final rates = validFills.map((f) => f.costPerLiter).toList();
    final maxRate = rates.reduce((a, b) => a > b ? a : b);
    final minRate = rates.reduce((a, b) => a < b ? a : b);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: const Color(0xFF1A1A1A),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.cyan.withValues(alpha: 0.2)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              "Petrol Rate Trend (₹/L)",
              style: TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 180,
              child: _buildLineChart(
                validFills,
                (f) => f.costPerLiter,
                Colors.cyan,
                maxRate,
                minRate,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEfficiencyMetrics(List<FuelFill> fills) {
    final validFills = fills.where((f) => f.kmPerRupee != null && f.kmPerRupee! > 0).toList();
    if (validFills.isEmpty) return const SizedBox.shrink();

    final maxEfficiency = validFills.map((f) => f.kmPerRupee!).reduce((a, b) => a > b ? a : b);
    final minEfficiency = validFills.map((f) => f.kmPerRupee!).reduce((a, b) => a < b ? a : b);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: const Color(0xFF1A1A1A),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.purpleAccent.withValues(alpha: 0.2)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text("Efficiency Trend (KM/₹)",
                style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            SizedBox(
              height: 180,
              child: _buildLineChart(
                  validFills, (f) => f.kmPerRupee!, Colors.purpleAccent, maxEfficiency, minEfficiency),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.purpleAccent.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  Column(
                    children: [
                      const Text("Best", style: TextStyle(color: Colors.white54, fontSize: 10)),
                      const SizedBox(height: 4),
                      Text(maxEfficiency.toStringAsFixed(3),
                          style: const TextStyle(color: Colors.greenAccent, fontSize: 14, fontWeight: FontWeight.bold)),
                    ],
                  ),
                  Container(width: 1, height: 40, color: Colors.white10),
                  Column(
                    children: [
                      const Text("Worst", style: TextStyle(color: Colors.white54, fontSize: 10)),
                      const SizedBox(height: 4),
                      Text(minEfficiency.toStringAsFixed(3),
                          style: const TextStyle(color: Colors.redAccent, fontSize: 14, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLineChart(List<FuelFill> fills, double Function(FuelFill) getValue, Color lineColor, double maxValue,
      double minValue) {
    if (fills.length < 2) {
      return const Center(
        child: Text("Need at least 2 entries", style: TextStyle(color: Colors.white54)),
      );
    }

    final span = maxValue - minValue;
    final padding = span > 0 ? span * 0.1 : (maxValue == 0 ? 1.0 : maxValue.abs() * 0.1);

    return CustomPaint(
      painter: LineChartPainter(
        values: fills.map(getValue).toList(),
        labels: fills.map((f) => DateFormat('MMM d').format(f.date)).toList(),
        lineColor: lineColor,
        minValue: minValue - padding,
        maxValue: maxValue + padding,
      ),
      size: const Size(double.infinity, 180),
    );
  }
}

class LineChartPainter extends CustomPainter {
  final List<double> values;
  final List<String> labels;
  final Color lineColor;
  final double minValue;
  final double maxValue;

  LineChartPainter({
    required this.values,
    required this.labels,
    required this.lineColor,
    required this.minValue,
    required this.maxValue,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;

    final paint = Paint()
      ..color = lineColor
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;

    final pointPaint = Paint()
      ..color = lineColor
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;

    final gridPaint = Paint()
      ..color = Colors.white10
      ..strokeWidth = 0.5;

    void textPainter(String text, Offset offset) {
      final span = TextSpan(
        text: text,
        style: const TextStyle(color: Colors.white54, fontSize: 10),
      );
      final tp = TextPainter(text: span, textDirection: ui.TextDirection.ltr);
      tp.layout();
      tp.paint(canvas, offset);
    }

    final padding = 40.0;
    final graphWidth = size.width - padding * 2;
    final graphHeight = size.height - padding * 2;

    // Draw grid lines
    for (int i = 0; i <= 4; i++) {
      final y = padding + (graphHeight / 4) * i;
      canvas.drawLine(Offset(padding, y), Offset(size.width - padding, y), gridPaint);
    }

    // Calculate points
    final points = <Offset>[];
    final range = maxValue - minValue;
    final safeRange = range > 0 ? range : 1.0;

    for (int i = 0; i < values.length; i++) {
      final x = values.length > 1
          ? padding + (graphWidth / (values.length - 1)) * i
          : padding + graphWidth / 2;
      final normalizedY = (values[i] - minValue) / safeRange;
      final y = padding + graphHeight - (graphHeight * normalizedY);
      points.add(Offset(x, y));
    }

    // Draw line
    for (int i = 0; i < points.length - 1; i++) {
      canvas.drawLine(points[i], points[i + 1], paint);
    }

    // Draw points
    for (final point in points) {
      canvas.drawPoints(ui.PointMode.points, [point], pointPaint);
    }

    // Draw labels (every nth label to avoid crowding)
    final labelStep = (values.length / 4).ceil().clamp(1, values.length);
    for (int i = 0; i < values.length; i += labelStep) {
      final x = values.length > 1
          ? padding + (graphWidth / (values.length - 1)) * i
          : padding + graphWidth / 2;
      textPainter(labels[i], Offset(x - 15, size.height - 20));
    }

    // Draw value labels on Y axis
    for (int i = 0; i <= 4; i++) {
      final value = minValue + (safeRange / 4) * i;
      final y = padding + (graphHeight / 4) * (4 - i);
      final label = value.toStringAsFixed(1);
      textPainter(label, Offset(5, y - 8));
    }
  }

  @override
  bool shouldRepaint(LineChartPainter oldDelegate) {
    return !listEquals(oldDelegate.values, values) ||
        !listEquals(oldDelegate.labels, labels) ||
        oldDelegate.lineColor != lineColor ||
        oldDelegate.minValue != minValue ||
        oldDelegate.maxValue != maxValue;
  }
}
