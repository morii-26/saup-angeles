import 'package:flutter/material.dart';

import '/enum/emergency_type.dart';
import '/models/admin/dispatcher_account_model.dart';
import '/models/admin/emergency_service_model.dart';
import '/utils/admin/department_style.dart';
import '/utils/app_colors.dart';
import '/widgets/admin/department_chip.dart';
import '/widgets/common/dashboard_stat_card.dart';

/// How a station is doing right now.
enum StationHealth {
  /// Active and has at least one dispatcher assigned: it can take reports.
  online,

  /// Active, but no dispatcher is assigned, so nobody is coordinating it.
  unstaffed,

  /// Deactivated.
  offline,
}

const _green = Color(0xFF15803D);

extension on StationHealth {
  Color get color => switch (this) {
        StationHealth.online => _green,
        StationHealth.unstaffed => AppColors.priorityMedium,
        StationHealth.offline => AppColors.text3,
      };
}

/// "Station Status": online / no dispatcher / offline totals, a bar per
/// department, and the stations that need attention. "Online" means active AND
/// staffed by at least one dispatcher.
class StationStatusCard extends StatelessWidget {
  const StationStatusCard({
    super.key,
    required this.stations,
    required this.dispatchers,
  });

  /// null = still loading.
  final List<EmergencyServiceModel>? stations;
  final List<DispatcherAccount>? dispatchers;

  static StationHealth healthOf(
    EmergencyServiceModel station,
    Set<String> staffedStationIds,
  ) {
    if (!station.isActive) return StationHealth.offline;

    return staffedStationIds.contains(station.id)
        ? StationHealth.online
        : StationHealth.unstaffed;
  }

  @override
  Widget build(BuildContext context) {
    final list = stations;
    final staff = dispatchers;

    return DashboardSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 16, 20, 4),
            child: Text(
              'Station Status',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.text1,
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 14),
            child: Text(
              'Online = active with at least one dispatcher assigned',
              style: TextStyle(fontSize: 12, color: AppColors.text2),
            ),
          ),
          const Divider(height: 1, color: AppColors.border),
          if (list == null || staff == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (list.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'No stations have been added yet.',
                style: TextStyle(fontSize: 13, color: AppColors.text2),
              ),
            )
          else
            _Body(stations: list, dispatchers: staff),
        ],
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.stations, required this.dispatchers});

  final List<EmergencyServiceModel> stations;
  final List<DispatcherAccount> dispatchers;

  @override
  Widget build(BuildContext context) {
    final staffed = {
      for (final d in dispatchers)
        if (d.assignedAgencyID.isNotEmpty) d.assignedAgencyID,
    };

    final health = {
      for (final s in stations) s.id: StationStatusCard.healthOf(s, staffed),
    };

    int count(StationHealth h) => health.values.where((v) => v == h).length;

    final attention = stations
        .where((s) => health[s.id] != StationHealth.online)
        .toList()
      ..sort((a, b) {
        // No dispatcher first (fixable now), then offline.
        final byHealth = health[a.id]!.index.compareTo(health[b.id]!.index);

        return byHealth != 0 ? byHealth : a.name.compareTo(b.name);
      });

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 28,
            runSpacing: 12,
            children: [
              _Total(
                health: StationHealth.online,
                label: 'Online',
                value: count(StationHealth.online),
              ),
              _Total(
                health: StationHealth.unstaffed,
                label: 'No dispatcher',
                value: count(StationHealth.unstaffed),
              ),
              _Total(
                health: StationHealth.offline,
                label: 'Offline',
                value: count(StationHealth.offline),
              ),
            ],
          ),
          const SizedBox(height: 20),
          for (final type in EmergencyType.values) ...[
            _DepartmentBar(
              type: type,
              online: stations
                  .where((s) =>
                      s.type == type && health[s.id] == StationHealth.online)
                  .length,
              unstaffed: stations
                  .where((s) =>
                      s.type == type && health[s.id] == StationHealth.unstaffed)
                  .length,
              offline: stations
                  .where((s) =>
                      s.type == type && health[s.id] == StationHealth.offline)
                  .length,
            ),
            const SizedBox(height: 12),
          ],
          const SizedBox(height: 4),
          const Text(
            'Needs attention',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.text2,
            ),
          ),
          const SizedBox(height: 8),
          if (attention.isEmpty)
            const Row(
              children: [
                Icon(Icons.check_circle_outline, size: 18, color: _green),
                SizedBox(width: 8),
                Text(
                  'All stations are online.',
                  style: TextStyle(fontSize: 13, color: AppColors.text1),
                ),
              ],
            )
          else ...[
            for (final station in attention.take(5))
              _AttentionRow(station: station, health: health[station.id]!),
            if (attention.length > 5)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '+ ${attention.length - 5} more in the Emergency Services tab',
                  style: const TextStyle(fontSize: 12, color: AppColors.text2),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _Total extends StatelessWidget {
  const _Total({required this.health, required this.label, required this.value});

  final StationHealth health;
  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: health.color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Text(
          '$value',
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            color: AppColors.text1,
          ),
        ),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 12, color: AppColors.text2)),
      ],
    );
  }
}

class _DepartmentBar extends StatelessWidget {
  const _DepartmentBar({
    required this.type,
    required this.online,
    required this.unstaffed,
    required this.offline,
  });

  final EmergencyType type;
  final int online;
  final int unstaffed;
  final int offline;

  @override
  Widget build(BuildContext context) {
    final total = online + unstaffed + offline;

    return Row(
      children: [
        SizedBox(
          width: 84,
          child: Text(
            type.label,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppColors.text1,
            ),
          ),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: SizedBox(
              height: 10,
              child: total == 0
                  ? const ColoredBox(color: AppColors.border)
                  : Row(
                      children: [
                        if (online > 0)
                          Expanded(
                            flex: online,
                            child: const ColoredBox(color: _green),
                          ),
                        if (unstaffed > 0)
                          Expanded(
                            flex: unstaffed,
                            child: ColoredBox(color: StationHealth.unstaffed.color),
                          ),
                        if (offline > 0)
                          Expanded(
                            flex: offline,
                            child: ColoredBox(color: StationHealth.offline.color),
                          ),
                      ],
                    ),
            ),
          ),
        ),
        SizedBox(
          width: 64,
          child: Text(
            total == 0 ? 'None' : '$online / $total',
            textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 12, color: AppColors.text2),
          ),
        ),
      ],
    );
  }
}

class _AttentionRow extends StatelessWidget {
  const _AttentionRow({required this.station, required this.health});

  final EmergencyServiceModel station;
  final StationHealth health;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: health.color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              station.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, color: AppColors.text1),
            ),
          ),
          const SizedBox(width: 8),
          DepartmentChip(type: station.type),
          const SizedBox(width: 10),
          Text(
            health == StationHealth.offline ? 'Offline' : 'No dispatcher',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: health.color,
            ),
          ),
        ],
      ),
    );
  }
}
