import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/fuel_fill.dart';
import '../services/fuel_service.dart';
import '../services/service_tracker_service.dart';
import '../services/settings_service.dart';
import '../theme/app_theme.dart';
import 'fuel_dashboard.dart';

class FuelPage extends StatefulWidget {
  const FuelPage({super.key});

  @override
  State<FuelPage> createState() => _FuelPageState();
}

class _FuelPageState extends State<FuelPage> {
  static const int _defaultVisibleFills = 10;
  bool _showAllFills = false;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        FuelService.instance,
        SettingsService.instance,
      ]),
      builder: (context, _) {
        final service = FuelService.instance;
        final fills = service.fills;
        final hasOlderFills = fills.length > _defaultVisibleFills;
        final visibleFills = _showAllFills
            ? fills
            : fills.take(_defaultVisibleFills).toList();

        return Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            title: const Text(
              "PETROL LOGS",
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
                icon: Icon(Icons.insights, color: SwiftTheme.accent),
                tooltip: 'Fuel Trends & Analytics',
                onPressed: _openAnalyticsPage,
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton(
            onPressed: () => _showFuelFormDialog(),
            backgroundColor: SwiftTheme.accent,
            child: const Icon(Icons.local_gas_station, color: Colors.black),
          ),
          body: service.isLoading
              ? Center(
                  child: CircularProgressIndicator(color: SwiftTheme.accent),
                )
              : fills.isEmpty
                  ? Column(
                      children: [
                        _buildSummaryHeader(service),
                        const Expanded(
                          child: Center(
                            child: Text(
                              "No petrol records yet.",
                              style: TextStyle(
                                color: Colors.white24,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ),
                      ],
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(10, 4, 10, 120),
                      itemCount:
                          1 + visibleFills.length + (hasOlderFills ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index == 0) {
                          return Column(
                            children: [
                              _buildSummaryHeader(service),
                              const SizedBox(height: 6),
                              // ignore: prefer_const_constructors
                              FuelDashboard(),
                              const SizedBox(height: 10),
                            ],
                          );
                        }
                        final fillIndex = index - 1;
                        if (hasOlderFills &&
                            fillIndex == visibleFills.length) {
                          return _buildLoadMoreButton(
                            hiddenCount: fills.length - _defaultVisibleFills,
                          );
                        }
                        return _buildFuelCard(visibleFills[fillIndex]);
                      },
                    ),
        );
      },
    );
  }

  void _openAnalyticsPage() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            title: const Text(
              "FUEL ANALYTICS",
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                letterSpacing: 2,
              ),
            ),
            backgroundColor: const Color(0xFF121212),
            foregroundColor: Colors.white,
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 16),
            // ignore: prefer_const_constructors
            child: FuelDashboard(initiallyExpanded: true),
          ),
        ),
      ),
    );
  }

  Widget _buildLoadMoreButton({required int hiddenCount}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          foregroundColor: SwiftTheme.accent,
          side: BorderSide(color: SwiftTheme.accent.withValues(alpha: 0.35)),
          backgroundColor: const Color(0xFF141414),
          minimumSize: const Size(double.infinity, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        onPressed: () => setState(() => _showAllFills = !_showAllFills),
        icon: Icon(
          _showAllFills ? Icons.expand_less : Icons.history,
          size: 18,
        ),
        label: Text(
          _showAllFills
              ? "SHOW LAST $_defaultVisibleFills ONLY"
              : "LOAD OLDER REFUELS ($hiddenCount hidden)",
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.8,
          ),
        ),
      ),
    );
  }

  Widget _buildSummaryHeader(FuelService service) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 8, 2, 4),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  SwiftTheme.accent.withValues(alpha: 0.1),
                  SwiftTheme.surfaceCard,
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: SwiftTheme.borderAccent,
              ),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    Expanded(
                      child: _summaryStat(
                        "AVG MILEAGE",
                        service.averageMileage.toStringAsFixed(1),
                        "KM/L",
                      ),
                    ),
                    Container(
                      width: 0.5,
                      height: 38,
                      color: SwiftTheme.borderSubtle,
                    ),
                    Expanded(
                      child: _summaryStat(
                        "KM/RUPEE",
                        service.averageKmPerRupee.toStringAsFixed(2),
                        "",
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  height: 0.5,
                  color: SwiftTheme.borderSubtle,
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    Expanded(
                      child: _summaryStat(
                        "TOTAL COST",
                        "₹${service.totalCostInr.toStringAsFixed(0)}",
                        "",
                      ),
                    ),
                    Container(
                      width: 0.5,
                      height: 38,
                      color: SwiftTheme.borderSubtle,
                    ),
                    Expanded(
                      child: _summaryStat(
                        "COST/L",
                        "₹${service.averageCostPerLiter.toStringAsFixed(2)}",
                        "",
                      ),
                    ),
                  ],
                ),
                if (service.averageCostPer100Km > 0) ...[
                  const SizedBox(height: 10),
                  Container(
                    height: 0.5,
                    color: SwiftTheme.borderSubtle,
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      Expanded(
                        child: _summaryStat(
                          "TOTAL FUEL",
                          service.totalFuel.toStringAsFixed(1),
                          "L",
                        ),
                      ),
                      Container(
                        width: 0.5,
                        height: 38,
                        color: SwiftTheme.borderSubtle,
                      ),
                      Expanded(
                        child: _summaryStat(
                          "COST/100KM",
                          "₹${service.averageCostPer100Km.toStringAsFixed(0)}",
                          "",
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (service.latestFill != null) ...[
            const SizedBox(height: 12),
            _buildLastFillDistanceCard(service),
          ],
        ],
      ),
    );
  }

  Widget _summaryStat(String label, String value, String unit) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: Colors.grey,
            fontSize: 9,
            letterSpacing: 0.8,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              value,
              style: SwiftTheme.tabular(
                const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  height: 1,
                ),
              ),
            ),
            if (unit.isNotEmpty) ...[
              const SizedBox(width: 2),
              Text(
                unit,
                style: TextStyle(
                  color: SwiftTheme.accent,
                  fontSize: 11,
                  height: 1,
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildLastFillDistanceCard(FuelService service) {
    final fill = service.latestFill!;
    final distance = service.latestDistanceSinceFillKm;
    final progress = (distance / 250).clamp(0.0, 1.0);

    return InkWell(
      onTap: () => _showEditDistanceDialog(fill),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              SwiftTheme.accent.withValues(alpha: 0.08),
              SwiftTheme.accent.withValues(alpha: 0.02),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: SwiftTheme.accent.withValues(alpha: 0.16),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const Text(
                      "KM SINCE FILL",
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                        letterSpacing: 0.8,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (fill.isDistanceManuallyAdjusted) ...[
                      const SizedBox(width: 6),
                      _statusChip("EDITED", Colors.cyan),
                    ] else if (fill.hasOdometer) ...[
                      const SizedBox(width: 6),
                      _statusChip(
                        "ODO ${fill.odometerKm!.toStringAsFixed(0)}",
                        Colors.greenAccent,
                      ),
                    ],
                  ],
                ),
                Row(
                  children: [
                    Text(
                      DateFormat('MMM dd').format(fill.date),
                      style: TextStyle(
                        color: SwiftTheme.accent,
                        fontSize: 11,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      Icons.edit_outlined,
                      color: SwiftTheme.accent,
                      size: 14,
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              "${distance.toStringAsFixed(1)} KM",
              style: const TextStyle(
                color: Colors.white,
                fontSize: 26,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress,
                backgroundColor: Colors.white10,
                color: SwiftTheme.accent,
                minHeight: 5,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              "Since ${DateFormat('MMM dd, hh:mm a').format(fill.date)} • tap to edit KM",
              style: const TextStyle(
                color: Colors.white54,
                fontSize: 10,
                height: 1.2,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statusChip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 9,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.4,
        ),
      ),
    );
  }

  Widget _buildFuelCard(FuelFill fill) {
    final isLatest = fill == FuelService.instance.latestFill;
    final distance = fill.distanceSinceFillKm ?? 0.0;

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 5),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF111111),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: SwiftTheme.accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.local_gas_station,
                  color: SwiftTheme.accent,
                  size: 18,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            DateFormat('MMM dd, yyyy').format(fill.date),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              height: 1.1,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (fill.isDistanceManuallyAdjusted) ...[
                          const SizedBox(width: 6),
                          _statusChip("EDITED", Colors.cyan),
                        ] else if (fill.hasOdometer) ...[
                          const SizedBox(width: 6),
                          _statusChip("ODO", Colors.greenAccent),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      "${fill.liters.toStringAsFixed(2)}L • ₹${fill.costInr.toStringAsFixed(0)}"
                      "${fill.hasOdometer ? ' • ${fill.odometerKm!.toStringAsFixed(0)} km odo' : ''}",
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 11,
                        height: 1.1,
                      ),
                    ),
                  ],
                ),
              ),
              if (fill.mileage != null)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      fill.mileage!.toStringAsFixed(1),
                      style: const TextStyle(
                        color: Colors.greenAccent,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        height: 1,
                      ),
                    ),
                    const Text(
                      "KM/L",
                      style: TextStyle(
                        color: Colors.greenAccent,
                        fontSize: 9,
                        height: 1,
                      ),
                    ),
                  ],
                )
              else
                const Text(
                  "—",
                  style: TextStyle(color: Colors.white24, fontSize: 16),
                ),
              const SizedBox(width: 8),
              PopupMenuButton(
                color: const Color(0xFF1E1E1E),
                itemBuilder: (context) => [
                  PopupMenuItem(
                    child: Row(
                      children: [
                        Icon(Icons.speed, color: SwiftTheme.accent, size: 18),
                        const SizedBox(width: 8),
                        const Text(
                          "Edit KM / Odo",
                          style: TextStyle(color: Colors.white),
                        ),
                      ],
                    ),
                    onTap: () => _showEditDistanceDialog(fill),
                  ),
                  PopupMenuItem(
                    child: const Row(
                      children: [
                        Icon(Icons.edit, color: Colors.cyan, size: 18),
                        SizedBox(width: 8),
                        Text("Edit", style: TextStyle(color: Colors.white)),
                      ],
                    ),
                    onTap: () => _showFuelFormDialog(existing: fill),
                  ),
                  PopupMenuItem(
                    child: const Row(
                      children: [
                        Icon(Icons.delete, color: Colors.redAccent, size: 18),
                        SizedBox(width: 8),
                        Text("Delete", style: TextStyle(color: Colors.white)),
                      ],
                    ),
                    onTap: () => _confirmDelete(fill),
                  ),
                ],
                child: const Icon(
                  Icons.more_vert,
                  color: Colors.white54,
                  size: 18,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _buildFillDistanceVisual(fill, distance: distance, showBar: isLatest),
          if (fill.kmPerRupee != null) ...[
            const SizedBox(height: 10),
            Container(
              height: 0.5,
              color: Colors.white.withValues(alpha: 0.08),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _statBadge(
                  "Cost/L",
                  "₹${fill.costPerLiter.toStringAsFixed(1)}",
                  Colors.cyan,
                ),
                _statBadge(
                  "KM/₹",
                  fill.kmPerRupee!.toStringAsFixed(2),
                  Colors.purpleAccent,
                ),
                _statBadge(
                  "Cost/100KM",
                  "₹${fill.costPer100Km!.toStringAsFixed(0)}",
                  Colors.amberAccent,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _statBadge(String label, String value, Color color) {
    return Expanded(
      child: Column(
        children: [
          Text(
            label,
            style: const TextStyle(
              color: Colors.white54,
              fontSize: 9,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.bold,
              height: 1,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFillDistanceVisual(
    FuelFill fill, {
    required double distance,
    required bool showBar,
  }) {
    final progress = (distance / 250).clamp(0.0, 1.0);
    return InkWell(
      onTap: () => _showEditDistanceDialog(fill),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  showBar ? "Distance since" : "KM driven",
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 10,
                    letterSpacing: 0.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Row(
                  children: [
                    Text(
                      "${distance.toStringAsFixed(1)} KM",
                      style: const TextStyle(
                        color: Colors.greenAccent,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.edit_outlined,
                      color: Colors.white38,
                      size: 12,
                    ),
                  ],
                ),
              ],
            ),
            if (showBar) ...[
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: progress,
                  backgroundColor: Colors.white.withValues(alpha: 0.08),
                  color: Colors.greenAccent,
                  minHeight: 4,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _showEditDistanceDialog(FuelFill fill) async {
    final gpsKm = FuelService.instance.gpsDistanceKmForFill(fill.id);
    final currentKm = fill.distanceSinceFillKm ?? fill.manualDistanceKm ?? gpsKm;
    final initialKmText = currentKm > 0 ? currentKm.toStringAsFixed(1) : '';
    final kmController = TextEditingController(text: initialKmText);
    final odoController = TextEditingController(
      text: fill.odometerKm != null ? fill.odometerKm!.toStringAsFixed(1) : '',
    );

    void addDelta(double delta) {
      final base = double.tryParse(kmController.text.trim()) ?? 0.0;
      final updated = (base + delta).clamp(0.0, 999999.0);
      kmController.text = updated.toStringAsFixed(1);
    }

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: SwiftTheme.surfaceElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final deltaText = fill.manualDeltaKm != null
                ? ' • Offset: ${fill.manualDeltaKm! >= 0 ? '+' : ''}${fill.manualDeltaKm!.toStringAsFixed(1)} km'
                : '';
            return SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  16,
                  20,
                  MediaQuery.of(context).viewInsets.bottom + 20,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          margin: const EdgeInsets.only(bottom: 14),
                          decoration: BoxDecoration(
                            color: Colors.white24,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const Text(
                        "EDIT KM DRIVEN",
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        "GPS tracked: ${gpsKm.toStringAsFixed(1)} KM$deltaText",
                        style:
                            const TextStyle(color: Colors.white54, fontSize: 12),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        "Future rides continue adding onto this tank automatically.",
                        style: TextStyle(color: Colors.white38, fontSize: 11),
                      ),
                      const SizedBox(height: 12),
                      _dialogInput(
                        controller: kmController,
                        hint: "KM Driven (e.g. 154.0)",
                        icon: Icons.route,
                        iconColor: Colors.greenAccent,
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [2.0, 5.0, 10.0, 12.0].map((delta) {
                          return ActionChip(
                            backgroundColor:
                                Colors.white.withValues(alpha: 0.08),
                            side: BorderSide(
                              color: SwiftTheme.accent.withValues(alpha: 0.35),
                            ),
                            label: Text(
                              "+${delta.toInt()} km",
                              style: TextStyle(
                                color: SwiftTheme.accent,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            onPressed: () =>
                                setDialogState(() => addDelta(delta)),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 14),
                      _dialogInput(
                        controller: odoController,
                        hint: "Bike Odometer at fill (optional, km)",
                        icon: Icons.speed,
                        iconColor: Colors.cyan,
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        "Tip: Entering odometer on consecutive fills auto-computes exact KM between tanks and syncs Garage.",
                        style: TextStyle(color: Colors.white38, fontSize: 10),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          if (fill.isDistanceManuallyAdjusted)
                            TextButton(
                              onPressed: () async {
                                final odoText = odoController.text.trim();
                                final odo = odoText.isEmpty
                                    ? null
                                    : double.tryParse(odoText);
                                await FuelService.instance.updateFillDistance(
                                  fill.id,
                                  odometerKm: odo,
                                  clearOdometer: odoText.isEmpty,
                                  resetToGps: true,
                                );
                                if (odo != null &&
                                    FuelService.instance.latestFill?.id ==
                                        fill.id) {
                                  await ServiceTrackerService.instance
                                      .syncFromFuelOdometer(odo, fill.date);
                                }
                                if (context.mounted) Navigator.pop(context);
                              },
                              child: const Text(
                                "RESET TO GPS",
                                style:
                                    TextStyle(color: Colors.cyan, fontSize: 12),
                              ),
                            ),
                          const Spacer(),
                          TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text(
                              "CANCEL",
                              style: TextStyle(
                                  color: Colors.white54, fontSize: 13),
                            ),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: SwiftTheme.accent,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 11,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            onPressed: () async {
                              final kmText = kmController.text.trim();
                              final odoText = odoController.text.trim();
                              final kmChanged = kmText != initialKmText;
                              final manualKm = (!kmChanged || kmText.isEmpty)
                                  ? null
                                  : double.tryParse(kmText);
                              final odo = odoText.isEmpty
                                  ? null
                                  : double.tryParse(odoText);

                              await FuelService.instance.updateFillDistance(
                                fill.id,
                                manualDistanceKm:
                                    (manualKm != null && manualKm >= 0)
                                        ? manualKm
                                        : null,
                                odometerKm:
                                    (odo != null && odo >= 0) ? odo : null,
                                clearOdometer: odoText.isEmpty,
                                resetToGps: kmChanged && kmText.isEmpty,
                              );
                              if (odo != null &&
                                  odo >= 0 &&
                                  FuelService.instance.latestFill?.id ==
                                      fill.id) {
                                await ServiceTrackerService.instance
                                    .syncFromFuelOdometer(odo, fill.date);
                              }
                              if (context.mounted) Navigator.pop(context);
                            },
                            child: const Text(
                              "SAVE",
                              style: TextStyle(
                                color: Colors.black,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      kmController.dispose();
      odoController.dispose();
    });
  }

  Future<void> _showFuelFormDialog({FuelFill? existing}) async {
    final isEdit = existing != null;
    final litersController = TextEditingController(
      text: isEdit ? existing.liters.toString() : '',
    );
    final costController = TextEditingController(
      text: isEdit ? existing.costInr.toStringAsFixed(0) : '',
    );
    final odoController = TextEditingController(
      text: existing?.odometerKm != null
          ? existing!.odometerKm!.toStringAsFixed(1)
          : '',
    );
    final initialManualText = (existing?.isDistanceManuallyAdjusted ?? false)
        ? (existing?.distanceSinceFillKm?.toStringAsFixed(1) ?? '')
        : '';
    final manualKmController = TextEditingController(
      text: initialManualText,
    );
    DateTime selectedDate = existing?.date ?? DateTime.now();

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: SwiftTheme.surfaceElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  16,
                  20,
                  MediaQuery.of(context).viewInsets.bottom + 20,
                ),
                child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(
                          color: Colors.white24,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    Text(
                      isEdit ? "EDIT PETROL" : "ADD PETROL",
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(height: 14),
                    _dialogInput(
                      controller: litersController,
                      hint: "Liters",
                      icon: Icons.local_gas_station,
                      iconColor: SwiftTheme.accent,
                    ),
                    const SizedBox(height: 12),
                    _dialogInput(
                      controller: costController,
                      hint: "Cost (₹)",
                      icon: Icons.currency_rupee,
                      iconColor: Colors.cyan,
                    ),
                    const SizedBox(height: 12),
                    _dialogInput(
                      controller: odoController,
                      hint: "Bike Odometer (optional, km)",
                      icon: Icons.speed,
                      iconColor: Colors.greenAccent,
                    ),
                    if (isEdit) ...[
                      const SizedBox(height: 12),
                      _dialogInput(
                        controller: manualKmController,
                        hint: "Override KM Driven (blank = auto)",
                        icon: Icons.route,
                        iconColor: Colors.amberAccent,
                      ),
                    ],
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: _pickerTile(
                            icon: Icons.calendar_today,
                            label:
                                DateFormat('MMM dd, yyyy').format(selectedDate),
                            onTap: () async {
                              final date = await showDatePicker(
                                context: context,
                                initialDate: selectedDate,
                                firstDate: DateTime(2020),
                                lastDate: DateTime.now(),
                              );
                              if (date != null) {
                                setDialogState(() {
                                  selectedDate = DateTime(
                                    date.year,
                                    date.month,
                                    date.day,
                                    selectedDate.hour,
                                    selectedDate.minute,
                                  );
                                });
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _pickerTile(
                            icon: Icons.access_time,
                            label: DateFormat('hh:mm a').format(selectedDate),
                            onTap: () async {
                              final time = await showTimePicker(
                                context: context,
                                initialTime:
                                    TimeOfDay.fromDateTime(selectedDate),
                              );
                              if (time != null) {
                                setDialogState(() {
                                  selectedDate = DateTime(
                                    selectedDate.year,
                                    selectedDate.month,
                                    selectedDate.day,
                                    time.hour,
                                    time.minute,
                                  );
                                });
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text(
                            "CANCEL",
                            style:
                                TextStyle(color: Colors.white54, fontSize: 13),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor:
                                isEdit ? Colors.cyan : SwiftTheme.accent,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 22,
                              vertical: 11,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: () async {
                            final liters =
                                double.tryParse(litersController.text);
                            final cost =
                                double.tryParse(costController.text) ?? 0.0;
                            final odoText = odoController.text.trim();
                            final odo = odoText.isEmpty
                                ? null
                                : double.tryParse(odoText);
                            final manualKmText = manualKmController.text.trim();
                            final manualKmChanged =
                                manualKmText != initialManualText;
                            final manualKm =
                                (!manualKmChanged || manualKmText.isEmpty)
                                    ? null
                                    : double.tryParse(manualKmText);

                            if (liters != null && liters > 0) {
                              if (isEdit) {
                                await FuelService.instance.editFill(
                                  existing.id,
                                  selectedDate,
                                  liters,
                                  cost,
                                  manualDistanceKm: manualKm,
                                  clearManualDistance:
                                      manualKmChanged && manualKmText.isEmpty,
                                  odometerKm: odo,
                                  clearOdometer: odoText.isEmpty,
                                );
                              } else {
                                await FuelService.instance.addFill(
                                  selectedDate,
                                  liters,
                                  costInr: cost,
                                  odometerKm: odo,
                                );
                              }
                              final latest = FuelService.instance.latestFill;
                              if (odo != null &&
                                  odo >= 0 &&
                                  latest != null &&
                                  ((isEdit && latest.id == existing.id) ||
                                      (!isEdit &&
                                          latest.date == selectedDate))) {
                                await ServiceTrackerService.instance
                                    .syncFromFuelOdometer(odo, selectedDate);
                              }
                              if (context.mounted) Navigator.pop(context);
                            }
                          },
                          child: const Text(
                            "SAVE",
                            style: TextStyle(
                              color: Colors.black,
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
        );
      },
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      litersController.dispose();
      costController.dispose();
      odoController.dispose();
      manualKmController.dispose();
    });
  }

  Widget _dialogInput({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    required Color iconColor,
  }) {
    return TextField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      style: const TextStyle(color: Colors.white, fontSize: 15),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: Colors.white30, fontSize: 13),
        prefixIcon: Icon(icon, color: iconColor, size: 18),
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.08),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 14,
        ),
      ),
    );
  }

  Widget _pickerTile({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 13),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(icon, color: SwiftTheme.accent, size: 16),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _confirmDelete(FuelFill fill) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A1A),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          "Delete Record?",
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        content: const Text(
          "Are you sure? This cannot be undone.",
          style: TextStyle(color: Colors.white70, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text(
              "CANCEL",
              style: TextStyle(color: Colors.white54),
            ),
          ),
          TextButton(
            onPressed: () {
              FuelService.instance.deleteFill(fill.id);
              Navigator.pop(context);
            },
            child: const Text(
              "DELETE",
              style: TextStyle(
                color: Colors.redAccent,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
