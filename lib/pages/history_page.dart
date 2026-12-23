import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';

import '../models/ride_photo.dart';
import '../services/ride_merge_service.dart';
import '../services/ride_service.dart';
import '../services/settings_service.dart';
import '../theme/app_theme.dart';
import '../utils/gpx_exporter.dart';
import '../widgets/combine_preview_sheet.dart';
import 'commute_stack_page.dart';
import 'monthly_reports_page.dart';
import 'ride_details_page.dart';

enum _LogFilter { all, named, commutes, photos }

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});
  @override
  State<HistoryPage> createState() => HistoryPageState();
}

class HistoryPageState extends State<HistoryPage> {
  List<dynamic> rides = [];
  bool isArchiveView = false;
  bool isViewingArchived = false;
  bool isSelectionMode = false;
  Set<int> selectedRides = {};
  String _searchQuery = '';
  _LogFilter _filter = _LogFilter.all;
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  static String parseArchiveDisplayName(String fileName) {
    final nameWithoutExt = fileName.replaceAll('.json', '');
    final parts = nameWithoutExt.split('_');
    if (parts.length >= 3) {
      return parts.sublist(1, parts.length - 1).join('_');
    }
    return parts.length > 1 ? parts[1] : 'Archive';
  }

  DateTime _sortDateOf(dynamic item) {
    if (item is Map && item['type'] == 'commute_stack') {
      final runs = (item['runs'] as List?) ?? [];
      if (runs.isNotEmpty && runs.first is Map) {
        final raw = (runs.first['date'] ?? runs.first['startTime']) as String?;
        final parsed = raw != null ? DateTime.tryParse(raw) : null;
        if (parsed != null) return parsed;
      }
      final created = item['createdAt'] as String?;
      return created != null
          ? (DateTime.tryParse(created) ?? DateTime.fromMillisecondsSinceEpoch(0))
          : DateTime.fromMillisecondsSinceEpoch(0);
    }
    if (item is Map && item['date'] is DateTime) {
      return item['date'] as DateTime;
    }
    if (item is Map && item['date'] is String) {
      return DateTime.tryParse(item['date'] as String) ??
          DateTime.fromMillisecondsSinceEpoch(0);
    }
    return DateTime.fromMillisecondsSinceEpoch(0);
  }

  Future<void> reload({String? specificFile, bool archiveView = false}) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      if (!mounted) return;
      setState(() {
        isArchiveView = archiveView;
        isViewingArchived = specificFile != null;
      });

      if (specificFile != null) {
        try {
          final content =
              await File('${dir.path}/$specificFile').readAsString();
          if (!mounted) return;
          setState(() => rides = jsonDecode(content));
        } catch (e) {
          debugPrint("❌ Error loading archive $specificFile: $e");
        }
      } else if (archiveView) {
        final files = dir.listSync().whereType<File>().where((f) {
          final name = f.path.split(Platform.pathSeparator).last;
          return name.startsWith('archive_') && name.endsWith('.json');
        }).toList();
        final List<dynamic> temp = [];
        for (var f in files) {
          final name = f.path.split(Platform.pathSeparator).last;
          try {
            final List<dynamic> content = jsonDecode(await f.readAsString());
            final DateTime date = content
                .map((r) => DateTime.parse(r['date']))
                .reduce((a, b) => a.isAfter(b) ? a : b);
            temp.add({
              'fileName': name,
              'date': date,
              'ridesCount': content.length,
            });
          } catch (e) {
            debugPrint("⚠️ Skipping invalid archive file: $name, error: $e");
          }
        }
        if (!mounted) return;
        setState(() {
          rides = temp;
          rides.sort((a, b) => b['date'].compareTo(a['date']));
        });
      } else {
        final files = dir.listSync().whereType<File>().toList();
        final List<dynamic> temp = [];
        for (var f in files) {
          final name = f.path.split(Platform.pathSeparator).last;
          if (!(name.startsWith('ride_') || name.startsWith('commute_')) ||
              !name.endsWith('.json')) {
            continue;
          }
          try {
            final Map<String, dynamic> data =
                jsonDecode(await f.readAsString());
            data['filePath'] = f.path;
            if (name.startsWith('commute_')) {
              data['type'] ??= 'commute_stack';
            }
            temp.add(data);
          } catch (e) {
            debugPrint(
              "⚠️ Skipping invalid log file: $name, error: $e",
            );
          }
        }
        if (!mounted) return;
        setState(() {
          rides = temp;
          rides.sort((a, b) => _sortDateOf(b).compareTo(_sortDateOf(a)));
        });
      }
    } catch (e) {
      debugPrint("⚠️ Error reloading history: $e");
    }
  }

  static int _parseDurationSeconds(String? raw) {
    if (raw == null) return 0;
    final parts = raw.split(':');
    if (parts.length != 3) return 0;
    return (int.tryParse(parts[0]) ?? 0) * 3600 +
        (int.tryParse(parts[1]) ?? 0) * 60 +
        (int.tryParse(parts[2]) ?? 0);
  }

  static String _formatTotalDuration(int seconds) {
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    if (h > 0) return '${h}h ${m}m';
    return '${m}m';
  }

  List<int> _filteredIndices() {
    final q = _searchQuery.trim().toLowerCase();
    final result = <int>[];

    for (int i = 0; i < rides.length; i++) {
      final item = rides[i];
      if (item is! Map) {
        result.add(i);
        continue;
      }

      if (isArchiveView || isViewingArchived) {
        result.add(i);
        continue;
      }

      final isStack = item['type'] == 'commute_stack';
      if (isSelectionMode && isStack) continue;

      if (_filter == _LogFilter.commutes && !isStack) continue;
      if (_filter == _LogFilter.named) {
        final n = (item['name'] as String?)?.trim() ?? '';
        if (n.isEmpty || isStack) continue;
      }
      if (_filter == _LogFilter.photos) {
        final photos = item['photos'] as List?;
        if (isStack || photos == null || photos.isEmpty) continue;
      }

      if (q.isNotEmpty) {
        final name = ((item['name'] as String?) ?? '').toLowerCase();
        final notes = ((item['notes'] as String?) ?? '').toLowerCase();
        final date = ((item['date'] as String?) ?? '').toLowerCase();
        if (!name.contains(q) && !notes.contains(q) && !date.contains(q)) {
          continue;
        }
      }

      result.add(i);
    }
    return result;
  }

  Widget _buildActiveTotalsHeader() {
    if (isArchiveView || isViewingArchived || rides.isEmpty) {
      return const SizedBox.shrink();
    }

    int rideCount = 0;
    double totalDistMeters = 0.0;
    double bestTopSpeed = 0.0;
    int totalSeconds = 0;

    void accumRide(Map r) {
      rideCount++;
      totalDistMeters +=
          ((r['distance'] ?? r['totalDistance']) as num?)?.toDouble() ?? 0.0;
      final spd = (r['topSpeed'] as num?)?.toDouble() ?? 0.0;
      if (spd > bestTopSpeed) bestTopSpeed = spd;
      totalSeconds += _parseDurationSeconds(r['duration'] as String?);
    }

    for (final item in rides) {
      if (item is! Map) continue;
      if (item['type'] == 'commute_stack') {
        final runs = (item['runs'] as List?) ?? [];
        for (final sub in runs) {
          if (sub is Map) accumRide(sub);
        }
      } else {
        accumRide(item);
      }
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: SwiftTheme.cardDecoration(
        color: SwiftTheme.surfaceCard,
        borderColor: SwiftTheme.borderAccent,
        radius: 16,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _summaryPill('RIDES', '$rideCount'),
          _summaryPill(
            'DISTANCE',
            '${(totalDistMeters / 1000).toStringAsFixed(1)} km',
          ),
          _summaryPill('TIME', _formatTotalDuration(totalSeconds)),
          _summaryPill('PEAK', '${bestTopSpeed.toStringAsFixed(0)} km/h'),
        ],
      ),
    );
  }

  Widget _buildSearchAndFilters() {
    if (isArchiveView || isViewingArchived || isSelectionMode || rides.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        children: [
          TextField(
            controller: _searchController,
            onChanged: (v) => setState(() => _searchQuery = v),
            style: const TextStyle(color: Colors.white, fontSize: 13),
            decoration: InputDecoration(
              hintText: 'Search rides by name, notes, date...',
              hintStyle: const TextStyle(color: Colors.white30, fontSize: 12),
              prefixIcon:
                  const Icon(Icons.search, color: Colors.white38, size: 18),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(
                        Icons.clear,
                        color: Colors.white38,
                        size: 16,
                      ),
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _searchQuery = '');
                      },
                    )
                  : null,
              filled: true,
              fillColor: SwiftTheme.surfaceCard,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: _LogFilter.values.map((f) {
                final selected = _filter == f;
                final label = switch (f) {
                  _LogFilter.all => 'All',
                  _LogFilter.named => 'Named',
                  _LogFilter.commutes => 'Commutes',
                  _LogFilter.photos => 'With Photos',
                };
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(label),
                    selected: selected,
                    selectedColor: SwiftTheme.accent,
                    backgroundColor: SwiftTheme.surfaceCard,
                    labelStyle: TextStyle(
                      color: selected ? Colors.black : Colors.white70,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                    onSelected: (_) => setState(() => _filter = f),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryPill(String label, String value) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: SwiftTheme.textSubtle,
            fontSize: 9,
            letterSpacing: 1,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          style: SwiftTheme.tabular(
            const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final visibleIndices = _filteredIndices();

    return ListenableBuilder(
      listenable: SettingsService.instance,
      builder: (context, _) => Scaffold(
        backgroundColor: SwiftTheme.bgBase,
        appBar: AppBar(
          title: Text(
            isSelectionMode
                ? "SELECT (${selectedRides.length})"
                : (isArchiveView
                    ? "ARCHIVES"
                    : (isViewingArchived ? "ARCHIVED RIDES" : "RIDE LOGS")),
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: Colors.white,
              letterSpacing: 1.5,
            ),
          ),
          backgroundColor: SwiftTheme.surface,
          actions: [
            if (isSelectionMode) ...[
              IconButton(
                icon: const Icon(Icons.close),
                tooltip: 'Cancel selection',
                onPressed: () => setState(() {
                  isSelectionMode = false;
                  selectedRides.clear();
                }),
              ),
              IconButton(
                icon: Icon(
                  Icons.layers,
                  color: selectedRides.isNotEmpty
                      ? SwiftTheme.accent
                      : Colors.white24,
                ),
                tooltip: 'Merge / Bundle',
                onPressed: selectedRides.isNotEmpty
                    ? () => _openMergeStudio(initialMode: MergeStudioMode.combine)
                    : null,
              ),
              _buildSelectionContextMenu(),
            ] else if (isArchiveView) ...[
            IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => reload(),
            ),
          ] else if (isViewingArchived) ...[
            IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => reload(archiveView: true),
            ),
          ] else ...[
            PopupMenuButton<String>(
              icon: Icon(Icons.more_vert, color: SwiftTheme.accent),
              tooltip: 'Logs Menu',
              color: SwiftTheme.surfaceElevated,
              onSelected: (value) {
                if (value == 'bundle') _bundleCommutesDialog();
                if (value == 'select') _startArchiveSelection();
                if (value == 'reports') {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => MonthlyReportsPage(
                        rideDetailsBuilder: (rideData) =>
                            RideDetailsPage(rideData: rideData),
                        onRidesRestored: () => reload(),
                      ),
                    ),
                  );
                }
                if (value == 'archives') reload(archiveView: true);
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'bundle',
                  child: Row(
                    children: [
                      Icon(Icons.layers, color: SwiftTheme.accent, size: 18),
                      const SizedBox(width: 10),
                      const Text(
                        'Bundle Commutes',
                        style: TextStyle(color: Colors.white),
                      ),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'select',
                  child: Row(
                    children: [
                      Icon(
                        Icons.checklist_rtl,
                        color: SwiftTheme.accent,
                        size: 18,
                      ),
                      const SizedBox(width: 10),
                      const Text(
                        'Select Rides',
                        style: TextStyle(color: Colors.white),
                      ),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'reports',
                  child: Row(
                    children: [
                      Icon(
                        Icons.summarize_outlined,
                        color: SwiftTheme.accent,
                        size: 18,
                      ),
                      const SizedBox(width: 10),
                      const Text(
                        'Monthly Reports',
                        style: TextStyle(color: Colors.white),
                      ),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'archives',
                  child: Row(
                    children: [
                      Icon(
                        Icons.archive_outlined,
                        color: SwiftTheme.accent,
                        size: 18,
                      ),
                      const SizedBox(width: 10),
                      const Text(
                        'Archives',
                        style: TextStyle(color: Colors.white),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
      body: rides.isEmpty
          ? const Center(
              child: Text(
                "No records yet.",
                style: TextStyle(color: Colors.white24),
              ),
            )
          : Column(
              children: [
                _buildActiveTotalsHeader(),
                _buildSearchAndFilters(),
                if (isSelectionMode && !isArchiveView && !isViewingArchived)
                  _buildBundleDropDock(),
                Expanded(
                  child: visibleIndices.isEmpty
                      ? const Center(
                          child: Text(
                            "No matching rides.",
                            style: TextStyle(color: Colors.white24),
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.only(bottom: 24),
                          itemCount: visibleIndices.length,
                          itemBuilder: (c, idx) {
                            final realIndex = visibleIndices[idx];
                            return _buildRideCard(rides[realIndex], realIndex);
                          },
                        ),
                ),
              ],
            ),
    ),
    );
  }

  Widget _buildSelectionContextMenu() {
    final hasAny = selectedRides.isNotEmpty;
    return PopupMenuButton<String>(
      icon: Icon(Icons.more_vert, color: SwiftTheme.accent),
      tooltip: 'Selection actions',
      color: SwiftTheme.surfaceElevated,
      onSelected: (value) {
        if (value == 'archive') _confirmArchive();
        if (value == 'delete') _confirmDeleteSelected();
        if (value == 'combine') {
          _openMergeStudio(initialMode: MergeStudioMode.combine);
        }
        if (value == 'stack') {
          _openMergeStudio(initialMode: MergeStudioMode.stack);
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'combine',
          enabled: hasAny,
          child: Row(
            children: [
              Icon(
                Icons.merge_type,
                color: hasAny ? SwiftTheme.accent : Colors.white24,
                size: 18,
              ),
              const SizedBox(width: 10),
              Text(
                'Combine Trip',
                style: TextStyle(color: hasAny ? Colors.white : Colors.white38),
              ),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'stack',
          enabled: hasAny,
          child: Row(
            children: [
              Icon(
                Icons.layers,
                color: hasAny ? SwiftTheme.green : Colors.white24,
                size: 18,
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  'Stack / Bundle',
                  style: TextStyle(color: hasAny ? Colors.white : Colors.white38),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: 'archive',
          enabled: hasAny,
          child: Row(
            children: [
              Icon(
                Icons.archive_outlined,
                color: hasAny ? SwiftTheme.accent : Colors.white24,
                size: 18,
              ),
              const SizedBox(width: 10),
              Text(
                'Archive Selected',
                style: TextStyle(color: hasAny ? Colors.white : Colors.white38),
              ),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'delete',
          enabled: hasAny,
          child: Row(
            children: [
              Icon(
                Icons.delete_outline,
                color: hasAny ? Colors.redAccent : Colors.white24,
                size: 18,
              ),
              const SizedBox(width: 10),
              Text(
                'Delete Selected',
                style: TextStyle(
                  color: hasAny ? Colors.redAccent : Colors.white38,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRideCard(dynamic ride, int index) {
    if (ride is Map && ride.containsKey('fileName')) {
      final displayName = parseArchiveDisplayName(ride['fileName'] as String);

      return GestureDetector(
        onTap: () => reload(specificFile: ride['fileName'] as String),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: const Color(0xFF1A1A1A),
            borderRadius: BorderRadius.circular(15),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayName,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      DateFormat('MMM dd, yyyy • hh:mm a')
                          .format(ride['date'] as DateTime),
                      style: const TextStyle(color: Colors.grey, fontSize: 12),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      "${ride['ridesCount']} rides",
                      style: TextStyle(
                        color: SwiftTheme.accent,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.edit, color: Colors.white54),
                    onPressed: () async {
                      final newName = await _showRenameDialog(
                        context,
                        "Rename Archive",
                        displayName,
                      );
                      if (newName != null && newName.isNotEmpty) {
                        final dir = await getApplicationDocumentsDirectory();
                        final oldName = ride['fileName'] as String;
                        final oldPath = '${dir.path}/$oldName';
                        final nameWithoutExt = oldName.replaceAll('.json', '');
                        final nameParts = nameWithoutExt.split('_');
                        final datePart = nameParts.length >= 3
                            ? nameParts.last
                            : DateTime.now()
                                .millisecondsSinceEpoch
                                .toString();
                        final newFileName =
                            "archive_${newName}_$datePart.json";
                        try {
                          await File(oldPath)
                              .rename('${dir.path}/$newFileName');
                          reload(archiveView: true);
                        } catch (e) {
                          debugPrint("❌ Error renaming archive: $e");
                        }
                      }
                    },
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.delete_outline,
                      color: Colors.white54,
                    ),
                    onPressed: () async {
                      final dir = await getApplicationDocumentsDirectory();
                      await File('${dir.path}/${ride['fileName']}').delete();
                      reload(archiveView: true);
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    if (ride is Map && ride['type'] == 'commute_stack') {
      return _buildCommuteStackCard(Map<String, dynamic>.from(ride));
    }

    final photos = (ride['photos'] as List?)
            ?.map((p) => RidePhoto.fromJson(Map<String, dynamic>.from(p)))
            .toList() ??
        [];
    final elevGain = (ride['elevationGain'] as num?)?.toDouble();
    final notes = (ride['notes'] as String?)?.trim() ?? '';

    return GestureDetector(
      onLongPress: !isViewingArchived && !isSelectionMode
          ? () => setState(() {
                isSelectionMode = true;
                selectedRides.add(index);
              })
          : null,
      onTap: isSelectionMode
          ? () => setState(() {
                if (selectedRides.contains(index)) {
                  selectedRides.remove(index);
                } else {
                  selectedRides.add(index);
                }
              })
          : () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => RideDetailsPage(
                    rideData: Map<String, dynamic>.from(ride),
                    onRideUpdated: () => reload(),
                  ),
                ),
              ),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: const Color(0xFF1A1A1A),
          borderRadius: BorderRadius.circular(15),
          border: isSelectionMode && selectedRides.contains(index)
              ? Border.all(color: SwiftTheme.accent)
              : null,
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (ride['name'] != null &&
                      (ride['name'] as String).isNotEmpty) ...[
                    Text(
                      (ride['name'] as String).toUpperCase(),
                      style: TextStyle(
                        color: SwiftTheme.accent,
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                  ],
                  Text(
                    DateFormat('yyyy-MM-dd : hh:mm a')
                        .format(DateTime.parse(ride['date'] as String)),
                    style: const TextStyle(color: Colors.grey, fontSize: 11),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Text(
                        "${(ride['distance'] / 1000).toStringAsFixed(2)} KM",
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        ride['duration'] as String,
                        style: TextStyle(
                          color: SwiftTheme.accent,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (elevGain != null && elevGain > 0) ...[
                        const SizedBox(width: 10),
                        Text(
                          "+${elevGain.toStringAsFixed(0)}m",
                          style: const TextStyle(
                            color: Colors.greenAccent,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (notes.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Text(
                      notes,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 11,
                      ),
                    ),
                  ],
                  if (photos.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const Icon(
                          Icons.photo_camera,
                          color: Colors.deepPurpleAccent,
                          size: 14,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          "${photos.length} photo${photos.length > 1 ? 's' : ''}",
                          style: const TextStyle(
                            color: Colors.deepPurpleAccent,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            if (isSelectionMode) ...[
              Draggable<List<Map<String, dynamic>>>(
                data: selectedRides.contains(index)
                    ? _selectedRideMaps()
                    : [Map<String, dynamic>.from(ride)],
                feedback: Material(
                  color: Colors.transparent,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: SwiftTheme.surfaceElevated,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: SwiftTheme.accent, width: 1.5),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.45),
                          blurRadius: 12,
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.layers, color: SwiftTheme.accent, size: 18),
                        const SizedBox(width: 8),
                        Builder(
                          builder: (_) {
                            final moveCount = selectedRides.contains(index)
                                ? selectedRides.length
                                : 1;
                            return Text(
                              'Move $moveCount ride${moveCount == 1 ? '' : 's'} to bundle',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                childWhenDragging: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Icon(
                    Icons.drag_indicator,
                    color: Colors.white24,
                    size: 22,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Icon(
                    Icons.drag_indicator,
                    color: selectedRides.contains(index)
                        ? SwiftTheme.accent
                        : Colors.white38,
                    size: 22,
                  ),
                ),
              ),
              Checkbox(
                value: selectedRides.contains(index),
                onChanged: (value) => setState(() {
                  if (value == true) {
                    selectedRides.add(index);
                  } else {
                    selectedRides.remove(index);
                  }
                }),
                activeColor: SwiftTheme.accent,
              ),
            ] else if (!isViewingArchived) ...[
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert, color: Colors.white54),
                color: const Color(0xFF2A2A2A),
                onSelected: (value) async {
                  final rideMap = Map<String, dynamic>.from(ride);
                  if (value == 'rename') _renameRide(rideMap);
                  if (value == 'add_to_bundle') _quickAddToBundle(rideMap);
                  if (value == 'share_file') {
                    RideExportHelper.shareRideJson(rideMap);
                  }
                  if (value == 'share_gpx') {
                    final points =
                        RideExportHelper.parseRoutePoints(rideMap['route']);
                    final dateStr = rideMap['date'] as String? ??
                        DateTime.now().toIso8601String();
                    RideExportHelper.shareRideGpx(points, dateStr);
                  }
                  if (value == 'delete') {
                    await RideService.instance.deleteRideAndPhotos(rideMap);
                    reload();
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'rename',
                    child: Row(
                      children: [
                        Icon(
                          Icons.edit_outlined,
                          color: SwiftTheme.accent,
                          size: 18,
                        ),
                        const SizedBox(width: 10),
                        const Text(
                          "Rename Ride",
                          style: TextStyle(color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'add_to_bundle',
                    child: Row(
                      children: [
                        Icon(
                          Icons.playlist_add,
                          color: SwiftTheme.accent,
                          size: 18,
                        ),
                        const SizedBox(width: 10),
                        const Text(
                          "Add to Bundle...",
                          style: TextStyle(color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'share_file',
                    child: Row(
                      children: [
                        Icon(
                          Icons.file_upload_outlined,
                          color: SwiftTheme.accent,
                          size: 18,
                        ),
                        const SizedBox(width: 10),
                        const Text(
                          "Export Ride File",
                          style: TextStyle(color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'share_gpx',
                    child: Row(
                      children: [
                        Icon(
                          Icons.map_outlined,
                          color: SwiftTheme.accent,
                          size: 18,
                        ),
                        const SizedBox(width: 10),
                        const Text(
                          "Export GPX Route",
                          style: TextStyle(color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'delete',
                    child: Row(
                      children: [
                        Icon(
                          Icons.delete_outline,
                          color: Colors.redAccent,
                          size: 18,
                        ),
                        SizedBox(width: 10),
                        Text(
                          "Delete",
                          style: TextStyle(color: Colors.redAccent),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCommuteStackCard(Map<String, dynamic> stack) {
    final name = (stack['name'] as String?) ?? 'Commute Stack';
    final runs = (stack['runs'] as List?)?.whereType<Map>().toList() ?? [];
    double totalDistMeters = 0.0;
    for (final r in runs) {
      totalDistMeters +=
          ((r['distance'] ?? r['totalDistance']) as num?)?.toDouble() ?? 0.0;
    }
    final avgKm = runs.isEmpty ? 0.0 : (totalDistMeters / runs.length) / 1000.0;

    return GestureDetector(
      onTap: () async {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => CommuteStackPage(
              stack: stack,
              onChanged: () => reload(),
            ),
          ),
        );
        reload();
      },
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        padding: const EdgeInsets.all(16),
        decoration: SwiftTheme.cardDecoration(
          color: SwiftTheme.surfaceCard,
          borderColor: SwiftTheme.borderAccent,
          radius: 16,
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: SwiftTheme.accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(Icons.layers, color: SwiftTheme.accent, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          name.toUpperCase(),
                          style: TextStyle(
                            color: SwiftTheme.accent,
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1.0,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: SwiftTheme.accent.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '${runs.length} RUNS',
                          style: TextStyle(
                            color: SwiftTheme.accent,
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    runs.isEmpty
                        ? 'Empty bundle shell • Ready for matching rides'
                        : 'Avg ${avgKm.toStringAsFixed(1)} km • Total ${(totalDistMeters / 1000).toStringAsFixed(1)} km',
                    style: TextStyle(
                      color: runs.isEmpty ? Colors.white54 : Colors.white70,
                      fontSize: 12,
                      fontStyle:
                          runs.isEmpty ? FontStyle.italic : FontStyle.normal,
                    ),
                  ),
                ],
              ),
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert, color: Colors.white54),
              color: SwiftTheme.surfaceElevated,
              onSelected: (v) async {
                if (v == 'rename') {
                  final newName = await _showRenameDialog(
                    context,
                    'Rename Commute Stack',
                    name,
                  );
                  if (newName != null && newName.isNotEmpty) {
                    await RideMergeService.instance.renameStack(stack, newName);
                    reload();
                  }
                } else if (v == 'unbundle') {
                  await RideMergeService.instance.unbundleAllFromStack(stack);
                  reload();
                } else if (v == 'delete') {
                  await RideMergeService.instance.deleteStack(stack);
                  reload();
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'rename',
                  child: Row(
                    children: [
                      Icon(Icons.edit_outlined, color: SwiftTheme.accent, size: 18),
                      const SizedBox(width: 10),
                      const Text('Rename Stack',
                          style: TextStyle(color: Colors.white)),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'unbundle',
                  child: Row(
                    children: [
                      Icon(Icons.call_split, color: Colors.white70, size: 18),
                      SizedBox(width: 10),
                      Text('Unbundle All',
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
                      Text('Delete Stack',
                          style: TextStyle(color: Colors.redAccent)),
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

  void _startArchiveSelection() => setState(() {
        isSelectionMode = true;
        selectedRides.clear();
      });

  Future<void> _bundleCommutesDialog() async {
    final respectTime = SettingsService.instance.autoBundleTimeWindow;
    final groups = await RideMergeService.instance.previewAutoBundleCandidates(
      respectTimeWindow: respectTime,
    );
    if (!mounted) return;

    if (groups.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No matching commute clusters (3+ similar unnamed rides) found.',
          ),
        ),
      );
      return;
    }

    final totalRides = groups.fold<int>(0, (s, g) => s + g.rides.length);
    final proceed = await showDialog<bool>(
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
              'Found ${groups.length} commute cluster(s) ($totalRides rides):',
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 10),
            ...groups.map(
              (g) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '• ${g.suggestedName} (${g.rides.length} runs)',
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
            child: const Text('Cancel', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: SwiftTheme.accent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Bundle Now',
              style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );

    if (proceed == true) {
      final res = await RideMergeService.instance.bundleSimilarRides(
        respectTimeWindow: respectTime,
        recordAutoRunTimestamp: true,
      );
      reload();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Bundled ${res.ridesBundled} ride(s) into ${res.stacksCreated + res.stacksUpdated} stack(s).',
          ),
        ),
      );
    }
  }

  Future<void> _openMergeStudio({
    MergeStudioMode initialMode = MergeStudioMode.combine,
    List<Map<String, dynamic>>? preselected,
  }) async {
    final chosen = preselected ??
        selectedRides
            .map((i) => Map<String, dynamic>.from(rides[i] as Map))
            .toList();
    if (chosen.isEmpty) return;

    final allUnbundled = rides
        .whereType<Map>()
        .where((r) => r['type'] != 'commute_stack')
        .map((r) => Map<String, dynamic>.from(r))
        .toList();

    final existingStacks = rides
        .whereType<Map>()
        .where((r) => r['type'] == 'commute_stack')
        .map((r) => Map<String, dynamic>.from(r))
        .toList();

    final initialKeys = chosen
        .map(
          (r) => (r['filePath'] ?? r['date'] ?? r['startTime'] ?? '').toString(),
        )
        .toSet();

    final result = await showModalBottomSheet<MergeStudioResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: SwiftTheme.surfaceElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => CombinePreviewSheet(
        allCandidateRides: allUnbundled,
        initialSelectedPathsOrDates: initialKeys,
        existingStacks: existingStacks,
        initialMode: initialMode,
      ),
    );

    if (result == null || result.rides.isEmpty) return;

    String feedback;
    if (result.mode == MergeStudioMode.combine) {
      if (result.rides.length < 2) return;
      await RideMergeService.instance.mergeRidesSequentially(
        result.rides,
        name: result.name,
      );
      feedback = 'Combined ${result.rides.length} rides into "${result.name}"';
    } else if (result.targetStack != null) {
      await RideMergeService.instance.appendRidesToStack(
        result.targetStack!,
        result.rides,
      );
      final targetName =
          (result.targetStack!['name'] as String?) ?? 'Bundle';
      feedback =
          'Added ${result.rides.length} ride(s) to "$targetName"';
    } else {
      if (result.rides.length < 2) return;
      await RideMergeService.instance.createCommuteStack(
        result.rides,
        name: result.name,
      );
      feedback =
          'Created "${result.name}" bundle with ${result.rides.length} runs';
    }

    if (!mounted) return;
    setState(() {
      isSelectionMode = false;
      selectedRides.clear();
    });
    reload();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(feedback)),
    );
  }

  Future<void> _quickAddToBundle(Map<String, dynamic> ride) async {
    final stacks =
        await RideMergeService.instance.loadAllCommuteStacks(attachFilePath: true);
    if (!mounted) return;

    stacks.sort((a, b) {
      final ma = RideMergeService.instance.ridesMatchStack(ride, a);
      final mb = RideMergeService.instance.ridesMatchStack(ride, b);
      if (ma != mb) return ma ? -1 : 1;
      return 0;
    });

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: SwiftTheme.surfaceElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 22),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
            const Text(
              'ADD RIDE TO BUNDLE',
              style: TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.0,
              ),
            ),
            const SizedBox(height: 12),
            if (stacks.isEmpty)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text(
                  'No existing commute bundles yet.',
                  style: TextStyle(color: Colors.white54, fontSize: 12),
                ),
              )
            else
              ...stacks.map((stack) {
                final sName = (stack['name'] as String?) ?? 'Commute Bundle';
                final count = ((stack['runs'] as List?)?.length ?? 0);
                final isMatch =
                    RideMergeService.instance.ridesMatchStack(ride, stack);
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: SwiftTheme.accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.layers, color: SwiftTheme.accent, size: 18),
                  ),
                  title: Row(
                    children: [
                      Flexible(
                        child: Text(
                          sName,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (isMatch) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: SwiftTheme.green.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'MATCH',
                            style: TextStyle(
                              color: SwiftTheme.green,
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  subtitle: Text(
                    '$count runs',
                    style: const TextStyle(color: Colors.white54, fontSize: 11),
                  ),
                  onTap: () async {
                    await RideMergeService.instance.appendRidesToStack(
                      stack,
                      [ride],
                    );
                    if (ctx.mounted) Navigator.pop(ctx);
                    reload();
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Added ride to "$sName"')),
                    );
                  },
                );
              }),
            const SizedBox(height: 8),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: SwiftTheme.accent,
                foregroundColor: Colors.black,
                minimumSize: const Size(double.infinity, 46),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () {
                Navigator.pop(ctx);
                _openMergeStudio(
                  initialMode: MergeStudioMode.stack,
                  preselected: [ride],
                );
              },
              icon: const Icon(Icons.add),
              label: const Text(
                'CREATE NEW BUNDLE IN STUDIO',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
            ),
          ),
        ),
      ),
    );
  }

  List<Map<String, dynamic>> _selectedRideMaps() {
    final sorted = selectedRides.toList()..sort();
    return [
      for (final idx in sorted)
        if (idx >= 0 &&
            idx < rides.length &&
            rides[idx] is Map &&
            rides[idx]['type'] != 'commute_stack')
          Map<String, dynamic>.from(rides[idx] as Map),
    ];
  }

  Future<void> _dropRidesOntoBundle(
    List<Map<String, dynamic>> incoming,
    Map<String, dynamic> targetStack,
  ) async {
    if (incoming.isEmpty) return;
    await RideMergeService.instance.appendRidesToStack(targetStack, incoming);
    if (!mounted) return;
    final bundleName = (targetStack['name'] as String?) ?? 'Bundle';
    setState(() {
      isSelectionMode = false;
      selectedRides.clear();
    });
    reload();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Moved ${incoming.length} ride(s) to "$bundleName"'),
      ),
    );
  }

  Widget _buildBundleDropDock() {
    final bundles = rides
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .where((m) => m['type'] == 'commute_stack')
        .toList();

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: SwiftTheme.surfaceCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: SwiftTheme.accent.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.swipe_up_alt, color: SwiftTheme.accent, size: 15),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  selectedRides.isEmpty
                      ? 'SELECT RIDES & DRAG HANDLE ONTO A BUNDLE'
                      : 'DRAG ${selectedRides.length} SELECTED (OR TAP BUNDLE) TO ADD',
                  style: TextStyle(
                    color: SwiftTheme.accent,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.8,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ...bundles.map((stack) {
                  final name = (stack['name'] as String?) ?? 'Bundle';
                  final count = ((stack['runs'] as List?)?.length ?? 0);
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: DragTarget<List<Map<String, dynamic>>>(
                      onWillAcceptWithDetails: (details) =>
                          details.data.isNotEmpty,
                      onAcceptWithDetails: (details) =>
                          _dropRidesOntoBundle(details.data, stack),
                      builder: (context, candidateData, _) {
                        final hovering = candidateData.isNotEmpty;
                        return InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: selectedRides.isNotEmpty
                              ? () => _dropRidesOntoBundle(
                                    _selectedRideMaps(),
                                    stack,
                                  )
                              : null,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 140),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: hovering
                                  ? SwiftTheme.accent
                                  : SwiftTheme.surfaceElevated,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: hovering
                                    ? SwiftTheme.accent
                                    : SwiftTheme.borderAccent,
                                width: hovering ? 1.8 : 1.0,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.layers,
                                  size: 14,
                                  color: hovering
                                      ? Colors.black
                                      : SwiftTheme.accent,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '$name ($count)',
                                  style: TextStyle(
                                    color:
                                        hovering ? Colors.black : Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  );
                }),
                DragTarget<List<Map<String, dynamic>>>(
                  onWillAcceptWithDetails: (details) => details.data.isNotEmpty,
                  onAcceptWithDetails: (details) => _openMergeStudio(
                    initialMode: MergeStudioMode.stack,
                    preselected: details.data,
                  ),
                  builder: (context, candidateData, _) {
                    final hovering = candidateData.isNotEmpty;
                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: selectedRides.isNotEmpty
                          ? () => _openMergeStudio(
                                initialMode: MergeStudioMode.stack,
                              )
                          : null,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: hovering
                              ? SwiftTheme.green
                              : SwiftTheme.green.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: SwiftTheme.green.withValues(alpha: 0.55),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.add,
                              size: 15,
                              color: hovering ? Colors.black : SwiftTheme.green,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'New Bundle',
                              style: TextStyle(
                                color: hovering ? Colors.black : SwiftTheme.green,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _confirmArchive() {
    if (selectedRides.isEmpty) return;
    _showArchiveNameDialog();
  }

  Future<void> _confirmDeleteSelected() async {
    final chosen = selectedRides
        .map((i) => Map<String, dynamic>.from(rides[i] as Map))
        .toList();
    if (chosen.isEmpty) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: SwiftTheme.surfaceElevated,
        title: Text(
          'Delete ${chosen.length} Ride${chosen.length == 1 ? '' : 's'}?',
          style: const TextStyle(color: Colors.white),
        ),
        content: const Text(
          'This removes the selected ride files, photos, and their distance entries from fuel mileage.',
          style: TextStyle(color: Colors.white70, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel', style: TextStyle(color: Colors.white54)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Delete',
              style: TextStyle(
                color: Colors.redAccent,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );

    if (confirm != true) return;
    for (final ride in chosen) {
      await RideService.instance.deleteRideAndPhotos(ride);
    }
    if (!mounted) return;
    setState(() {
      isSelectionMode = false;
      selectedRides.clear();
    });
    reload();
  }

  Future<void> _showArchiveNameDialog() async {
    String archiveName = '';
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Name Your Archive'),
        content: TextField(
          onChanged: (v) => archiveName = v,
          decoration: const InputDecoration(hintText: 'Enter archive name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              if (archiveName.isNotEmpty) {
                Navigator.of(ctx).pop();
                _performArchive(selectedRides, archiveName);
              }
            },
            child: const Text('Archive'),
          ),
        ],
      ),
    );
  }

  Future<void> _performArchive(Set<int> selectedIndices, String name) async {
    final dir = await getApplicationDocumentsDirectory();
    final List<dynamic> toArchive =
        selectedIndices.map((i) => rides[i]).toList();
    if (toArchive.isEmpty) return;

    for (var ride in toArchive) {
      if (ride.containsKey('filePath')) {
        await File(ride['filePath'] as String).delete();
      }
    }

    final timestamp = DateTime.now().millisecondsSinceEpoch.toString();
    final fileName = "archive_${name}_$timestamp.json";
    final file = File('${dir.path}/$fileName');
    try {
      await file.writeAsString(jsonEncode(toArchive));
    } catch (e) {
      debugPrint("❌ Archive write failed: $e");
    }
    setState(() {
      isSelectionMode = false;
      selectedRides.clear();
    });
    reload();
  }

  Future<void> renameRideByPath(String filePath) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) return;
      final Map<String, dynamic> data = jsonDecode(await file.readAsString());
      data['filePath'] = filePath;
      await _renameRide(data);
    } catch (e) {
      debugPrint("❌ Error opening ride to rename: $e");
    }
  }

  Future<void> _renameRide(Map<String, dynamic> ride) async {
    final currentName = ride['name'] as String? ?? '';
    final newName = await _showRenameDialog(context, "Rename Ride", currentName);
    if (newName == null || newName.isEmpty) return;

    try {
      final filePath = ride['filePath'] as String;
      final file = File(filePath);
      final Map<String, dynamic> data = jsonDecode(await file.readAsString());
      data['name'] = newName;
      await file.writeAsString(jsonEncode(data));
      reload();
    } catch (e) {
      debugPrint("❌ Error renaming ride: $e");
    }
  }

  Future<String?> _showRenameDialog(
    BuildContext context,
    String title,
    String currentName,
  ) async {
    final controller = TextEditingController(text: currentName);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: const Color(0xFF1E1E1E),
          title: Text(title, style: const TextStyle(color: Colors.white)),
          content: TextField(
            autofocus: true,
            controller: controller,
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              hintText: 'Enter name',
              hintStyle: const TextStyle(color: Colors.white24),
              enabledBorder: const UnderlineInputBorder(
                borderSide: BorderSide(color: Colors.white24),
              ),
              focusedBorder: UnderlineInputBorder(
                borderSide: BorderSide(color: SwiftTheme.accent),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text(
                'Cancel',
                style: TextStyle(color: Colors.white54),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
              child: Text(
                'Save',
                style: TextStyle(color: SwiftTheme.accent),
              ),
            ),
          ],
        );
      },
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      controller.dispose();
    });
    return result;
  }
}
