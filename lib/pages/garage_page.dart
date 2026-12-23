import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/service_task.dart';
import '../services/fuel_service.dart';
import '../services/service_tracker_service.dart';
import '../services/settings_service.dart';
import '../theme/app_theme.dart';

class GaragePage extends StatefulWidget {
  const GaragePage({super.key});

  @override
  State<GaragePage> createState() => GaragePageState();
}

class GaragePageState extends State<GaragePage> {
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        ServiceTrackerService.instance,
        FuelService.instance,
        SettingsService.instance,
      ]),
      builder: (context, _) {
        final service = ServiceTrackerService.instance;
        final now = DateTime.now();
        final odoKm = service.effectiveOdometerKm;
        final tasks = List<ServiceTask>.from(service.tasks)
          ..sort((a, b) {
            int rank(ServiceStatus s) {
              switch (s) {
                case ServiceStatus.overdue:
                  return 0;
                case ServiceStatus.dueSoon:
                  return 1;
                case ServiceStatus.unlogged:
                  return 2;
                case ServiceStatus.ok:
                  return 3;
              }
            }

            return rank(a.statusFor(now, odoKm))
                .compareTo(rank(b.statusFor(now, odoKm)));
          });

        int okCount = 0;
        int dueSoonCount = 0;
        int overdueCount = 0;
        for (final t in tasks) {
          final st = t.statusFor(now, odoKm);
          if (st == ServiceStatus.overdue) {
            overdueCount++;
          } else if (st == ServiceStatus.dueSoon) {
            dueSoonCount++;
          } else if (st == ServiceStatus.ok) {
            okCount++;
          }
        }

        return Scaffold(
          backgroundColor: SwiftTheme.bgBase,
          appBar: AppBar(
            title: const Text(
              'GARAGE • BIKE CARE',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.8,
              ),
            ),
            backgroundColor: SwiftTheme.surface,
            foregroundColor: Colors.white,
            actions: [
              IconButton(
                icon: Icon(Icons.speed, color: SwiftTheme.accent),
                tooltip: 'Calibrate bike odometer',
                onPressed: _showOdometerDialog,
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton(
            heroTag: 'add_service_task_fab',
            onPressed: () => _showTaskSheet(),
            backgroundColor: SwiftTheme.accent,
            child: const Icon(Icons.add, color: Colors.black),
          ),
          body: service.isLoading
              ? Center(
                  child: CircularProgressIndicator(color: SwiftTheme.accent),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 100),
                  children: [
                    _buildOdoHealthCard(
                      odoKm: odoKm,
                      okCount: okCount,
                      dueSoonCount: dueSoonCount,
                      overdueCount: overdueCount,
                    ),
                    const SizedBox(height: 16),
                    if (tasks.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 48),
                        child: Center(
                          child: Text(
                            'No maintenance tasks yet. Tap + to add one.',
                            style:
                                TextStyle(color: Colors.white38, fontSize: 13),
                          ),
                        ),
                      )
                    else
                      ...tasks.map((t) => _buildTaskCard(t, now, odoKm)),
                  ],
                ),
        );
      },
    );
  }

  Widget _buildOdoHealthCard({
    required double odoKm,
    required int okCount,
    required int dueSoonCount,
    required int overdueCount,
  }) {
    return InkWell(
      onTap: _showOdometerDialog,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              SwiftTheme.accent.withValues(alpha: 0.12),
              SwiftTheme.surfaceCard,
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: SwiftTheme.borderAccent),
        ),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'BIKE ODOMETER (SYNCED)',
                      style: TextStyle(
                        color: SwiftTheme.textMuted,
                        fontSize: 10,
                        letterSpacing: 1.2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          odoKm.toStringAsFixed(0),
                          style: SwiftTheme.tabular(
                            const TextStyle(
                              color: Colors.white,
                              fontSize: 28,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'KM',
                          style: TextStyle(
                            color: SwiftTheme.accent,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.tune, color: SwiftTheme.accent, size: 14),
                      const SizedBox(width: 5),
                      const Text(
                        'CALIBRATE',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                _healthChip('GOOD', '$okCount', SwiftTheme.green),
                const SizedBox(width: 8),
                _healthChip('DUE SOON', '$dueSoonCount', SwiftTheme.warning),
                const SizedBox(width: 8),
                _healthChip('OVERDUE', '$overdueCount', SwiftTheme.danger),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _healthChip(String label, String count, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Column(
          children: [
            Text(
              count,
              style: SwiftTheme.tabular(
                TextStyle(
                  color: color,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: const TextStyle(
                color: SwiftTheme.textMuted,
                fontSize: 9,
                letterSpacing: 0.8,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTaskCard(ServiceTask task, DateTime now, double odoKm) {
    final status = task.statusFor(now, odoKm);
    final snoozed = task.isSnoozed(now);
    final statusColor = switch (status) {
      ServiceStatus.overdue => SwiftTheme.danger,
      ServiceStatus.dueSoon => SwiftTheme.warning,
      ServiceStatus.ok => SwiftTheme.green,
      ServiceStatus.unlogged => SwiftTheme.accent,
    };
    final statusLabel = switch (status) {
      ServiceStatus.overdue => 'OVERDUE',
      ServiceStatus.dueSoon => 'DUE SOON',
      ServiceStatus.ok => snoozed ? 'SNOOZED' : 'OK',
      ServiceStatus.unlogged => 'START',
    };

    final ratio = task.progressRatio(now, odoKm).clamp(0.0, 1.0);
    final subtitle = _buildSubtitle(task, now, odoKm);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(15),
      decoration: SwiftTheme.cardDecoration(
        color: SwiftTheme.surfaceCard,
        borderColor: status == ServiceStatus.overdue
            ? SwiftTheme.danger.withValues(alpha: 0.45)
            : (status == ServiceStatus.dueSoon
                ? SwiftTheme.warning.withValues(alpha: 0.35)
                : SwiftTheme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(task.iconData, color: statusColor, size: 20),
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
                            task.name,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (task.alertsMuted) ...[
                          const SizedBox(width: 6),
                          const Icon(
                            Icons.notifications_off_outlined,
                            color: Colors.white38,
                            size: 14,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: SwiftTheme.textMuted,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: statusColor.withValues(alpha: 0.4)),
                ),
                child: Text(
                  statusLabel,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 9,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.7,
                  ),
                ),
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert, color: Colors.white54, size: 18),
                color: SwiftTheme.surfaceElevated,
                onSelected: (v) async {
                  if (v == 'history') _showHistoryDialog(task);
                  if (v == 'edit') _showTaskSheet(existing: task);
                  if (v == 'mute') {
                    await ServiceTrackerService.instance.toggleMute(task.id);
                  }
                  if (v == 'delete') {
                    await ServiceTrackerService.instance.deleteTask(task.id);
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'history',
                    child: Row(
                      children: [
                        Icon(Icons.history, color: SwiftTheme.accent, size: 18),
                        const SizedBox(width: 10),
                        Text(
                          'History (${task.history.length})',
                          style: const TextStyle(color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'edit',
                    child: Row(
                      children: [
                        Icon(Icons.edit_outlined, color: SwiftTheme.accent, size: 18),
                        const SizedBox(width: 10),
                        const Text(
                          'Edit Intervals',
                          style: TextStyle(color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'mute',
                    child: Row(
                      children: [
                        Icon(
                          task.alertsMuted
                              ? Icons.notifications_active_outlined
                              : Icons.notifications_off_outlined,
                          color: Colors.white70,
                          size: 18,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          task.alertsMuted ? 'Unmute Alerts' : 'Mute Alerts',
                          style: const TextStyle(color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'delete',
                    child: Row(
                      children: [
                        Icon(Icons.delete_outline, color: Colors.redAccent, size: 18),
                        SizedBox(width: 10),
                        Text(
                          'Delete Task',
                          style: TextStyle(color: Colors.redAccent),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          if (task.lastDoneDate != null) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: ratio,
                backgroundColor: Colors.white10,
                color: statusColor,
                minHeight: 5,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              if (task.lastDoneDate != null)
                Text(
                  'Last: ${DateFormat('MMM dd').format(task.lastDoneDate!)}',
                  style: const TextStyle(
                    color: SwiftTheme.textSubtle,
                    fontSize: 11,
                  ),
                )
              else
                const Text(
                  'Not logged yet',
                  style: TextStyle(
                    color: SwiftTheme.textSubtle,
                    fontSize: 11,
                  ),
                ),
              const Spacer(),
              if (status == ServiceStatus.overdue ||
                  status == ServiceStatus.dueSoon)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white70,
                      side: const BorderSide(color: SwiftTheme.borderSubtle),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      minimumSize: Size.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () =>
                        ServiceTrackerService.instance.snoozeTask(task.id),
                    child: const Text(
                      'SNOOZE 3D',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: SwiftTheme.accent,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  minimumSize: Size.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: () async {
                  await ServiceTrackerService.instance.markDoneToday(task.id);
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('${task.name} marked done today!'),
                      duration: const Duration(seconds: 2),
                    ),
                  );
                },
                icon: const Icon(Icons.check, size: 15),
                label: const Text(
                  'DONE TODAY',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _buildSubtitle(ServiceTask task, DateTime now, double odoKm) {
    final parts = <String>[];
    if (task.lastDoneDate == null) {
      if (task.intervalDays != null) parts.add('Every ${task.intervalDays}d');
      if (task.intervalKm != null) {
        parts.add('Every ${task.intervalKm!.toStringAsFixed(0)} km');
      }
      return parts.isEmpty ? 'Custom interval' : parts.join(' • ');
    }

    final dRem = task.daysRemaining(now);
    if (dRem != null) {
      parts.add(dRem <= 0 ? '${dRem.abs()}d overdue' : '${dRem}d left');
    }
    final kRem = task.kmRemaining(odoKm);
    if (kRem != null) {
      parts.add(
        kRem <= 0
            ? '${kRem.abs().toStringAsFixed(0)} km overdue'
            : '${kRem.toStringAsFixed(0)} km left',
      );
    }
    return parts.join(' • ');
  }

  Future<void> _showOdometerDialog() async {
    final controller = TextEditingController(
      text: ServiceTrackerService.instance.effectiveOdometerKm.toStringAsFixed(0),
    );
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: SwiftTheme.surfaceElevated,
        title: const Text(
          'Calibrate Bike Odometer',
          style: TextStyle(color: Colors.white),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Enter your bike dash odometer reading in KM. Future rides automatically add onto this total.',
              style: TextStyle(color: Colors.white54, fontSize: 12),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              autofocus: true,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: 'e.g. 12450',
                hintStyle: const TextStyle(color: Colors.white24),
                suffixText: 'KM',
                suffixStyle: TextStyle(color: SwiftTheme.accent),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('CANCEL', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: SwiftTheme.accent),
            onPressed: () async {
              final val = double.tryParse(controller.text.trim());
              if (val != null && val >= 0) {
                await ServiceTrackerService.instance.setCurrentOdometerKm(val);
              }
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text(
              'SAVE',
              style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => controller.dispose());
  }

  Future<void> _showTaskSheet({ServiceTask? existing}) async {
    final nameController = TextEditingController(text: existing?.name ?? '');
    final daysController = TextEditingController(
      text: existing?.intervalDays?.toString() ?? '30',
    );
    final kmController = TextEditingController(
      text: existing?.intervalKm?.toStringAsFixed(0) ?? '',
    );
    String iconKey = existing?.iconKey ?? 'wrench';

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: SwiftTheme.surfaceElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                20,
                18,
                20,
                MediaQuery.of(ctx).viewInsets.bottom + 20,
              ),
              child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  existing == null ? 'ADD BIKE CARE TASK' : 'EDIT TASK',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: nameController,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'Task name',
                    labelStyle: TextStyle(color: Colors.white54),
                    hintText: 'e.g. Air Filter Clean',
                    hintStyle: TextStyle(color: Colors.white24),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: daysController,
                        keyboardType: TextInputType.number,
                        style: const TextStyle(color: Colors.white),
                        decoration: const InputDecoration(
                          labelText: 'Every (days)',
                          labelStyle: TextStyle(color: Colors.white54),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: kmController,
                        keyboardType: TextInputType.number,
                        style: const TextStyle(color: Colors.white),
                        decoration: const InputDecoration(
                          labelText: 'Every (km, opt)',
                          labelStyle: TextStyle(color: Colors.white54),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  children: const [
                    ('wash', Icons.local_car_wash),
                    ('tire', Icons.tire_repair),
                    ('chain', Icons.link),
                    ('brake', Icons.disc_full),
                    ('oil', Icons.oil_barrel),
                    ('wrench', Icons.build_circle_outlined),
                  ].map((pair) {
                    final selected = iconKey == pair.$1;
                    return ChoiceChip(
                      label: Icon(
                        pair.$2,
                        size: 18,
                        color: selected ? Colors.black : Colors.white70,
                      ),
                      selected: selected,
                      selectedColor: SwiftTheme.accent,
                      backgroundColor: Colors.white10,
                      onSelected: (_) => setSheetState(() => iconKey = pair.$1),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 18),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: SwiftTheme.accent,
                    minimumSize: const Size(double.infinity, 48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () async {
                    final name = nameController.text.trim();
                    if (name.isEmpty) return;
                    final days = int.tryParse(daysController.text.trim());
                    final km = double.tryParse(kmController.text.trim());
                    if (existing == null) {
                      await ServiceTrackerService.instance.addTask(
                        name: name,
                        iconKey: iconKey,
                        intervalDays: (days != null && days > 0) ? days : null,
                        intervalKm: (km != null && km > 0) ? km : null,
                      );
                    } else {
                      await ServiceTrackerService.instance.updateTask(
                        existing.copyWith(
                          name: name,
                          iconKey: iconKey,
                          intervalDays: (days != null && days > 0) ? days : null,
                          clearIntervalDays: days == null || days <= 0,
                          intervalKm: (km != null && km > 0) ? km : null,
                          clearIntervalKm: km == null || km <= 0,
                        ),
                      );
                    }
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  child: const Text(
                    'SAVE TASK',
                    style: TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
        },
      ),
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      nameController.dispose();
      daysController.dispose();
      kmController.dispose();
    });
  }

  void _showHistoryDialog(ServiceTask task) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: SwiftTheme.surfaceElevated,
        title: Text(
          '${task.name} History',
          style: const TextStyle(color: Colors.white),
        ),
        content: task.history.isEmpty
            ? const Text(
                'No service completions recorded yet.',
                style: TextStyle(color: Colors.white54, fontSize: 13),
              )
            : SizedBox(
                width: double.maxFinite,
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: task.history.length,
                  separatorBuilder: (_, __) =>
                      const Divider(color: Colors.white12, height: 12),
                  itemBuilder: (_, i) {
                    final entry = task.history[i];
                    return Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          DateFormat('MMM dd, yyyy').format(entry.date),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                          ),
                        ),
                        Text(
                          '${entry.odometerKm.toStringAsFixed(0)} km',
                          style: TextStyle(
                            color: SwiftTheme.accent,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('CLOSE'),
          ),
        ],
      ),
    );
  }
}
