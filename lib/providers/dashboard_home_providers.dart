import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/report_priority.dart';
import '/enum/report_status.dart';
import '/models/report_model.dart';
import '/models/responder_model.dart';
import '/models/team_model.dart';
import '/providers/dashboard_stats_provider.dart';
import '/providers/team_provider.dart';
import '/services/clock/app_clock.dart';
import '/viewmodels/reports_viewmodel.dart';

// ─── Active reports (KPI card) ─────────────────────────────────────────────

/// Numbers behind the "Active Reports" card's caption and progress bar.
class ActiveReportsSummary {
  const ActiveReportsSummary({
    required this.active,
    required this.assigned,
    required this.criticalAwaitingUnit,
  });

  /// Reports that are not resolved yet.
  final int active;

  /// Of those, how many already have a responder assigned.
  final int assigned;

  /// Of those, critical ones that still have no responder.
  final int criticalAwaitingUnit;

  /// Share of active reports that already have a unit (0..1).
  double get coverage => active == 0 ? 0 : assigned / active;
}

ActiveReportsSummary summarizeActiveReports(Iterable<ReportModel> reports) {
  var active = 0;
  var assigned = 0;
  var critical = 0;

  for (final report in reports) {
    if (report.status == ReportStatus.resolved) continue;

    active++;

    final hasUnit = report.assignedTo.trim().isNotEmpty;

    if (hasUnit) {
      assigned++;
    } else if (report.priority == ReportPriorityEnum.critical) {
      critical++;
    }
  }

  return ActiveReportsSummary(
    active: active,
    assigned: assigned,
    criticalAwaitingUnit: critical,
  );
}

final activeReportsSummaryProvider =
    Provider.autoDispose<ActiveReportsSummary>((ref) {
  final reports = ref.watch(reportProvider.select((s) => s.reports));

  return summarizeActiveReports(reports);
});

// ─── Incident statistics (today) ───────────────────────────────────────────

class TodayIncidentStats {
  const TodayIncidentStats({
    required this.total,
    required this.highPriority,
    required this.resolved,
  });

  /// Reports created today.
  final int total;

  /// Of those, High or Critical.
  final int highPriority;

  /// Of those, already resolved.
  final int resolved;

  /// Resolved share of today's reports (0..1); 0 when there are none.
  double get resolutionRate => total == 0 ? 0 : resolved / total;

  int get resolutionPercent => (resolutionRate * 100).round();
}

/// "Today" is the calendar day of [now] (the app clock) in local time.
TodayIncidentStats computeTodayStats(
  Iterable<ReportModel> reports,
  DateTime now,
) {
  final today = now.toLocal();

  var total = 0;
  var high = 0;
  var resolved = 0;

  for (final report in reports) {
    final created = report.createdAt.toLocal();

    final sameDay = created.year == today.year &&
        created.month == today.month &&
        created.day == today.day;

    if (!sameDay) continue;

    total++;

    if (report.priority == ReportPriorityEnum.high ||
        report.priority == ReportPriorityEnum.critical) {
      high++;
    }

    if (report.status == ReportStatus.resolved) resolved++;
  }

  return TodayIncidentStats(
    total: total,
    highPriority: high,
    resolved: resolved,
  );
}

final todayIncidentStatsProvider =
    Provider.autoDispose<TodayIncidentStats>((ref) {
  final reports = ref.watch(reportProvider.select((s) => s.reports));

  return computeTodayStats(reports, AppClock.now());
});

// ─── Dispatch queue ────────────────────────────────────────────────────────

/// Where a unit stands in the queue. [onCall] covers a unit locked to a
/// report whose status is not (yet) dispatched or on scene: accepted but not
/// dispatched, pending, already resolved but not released, or a report this
/// station's list does not hold.
enum DispatchQueueStatus { dispatched, onScene, onCall, available }

class DispatchQueueEntry {
  const DispatchQueueEntry({
    required this.responderId,
    required this.name,
    required this.detail,
    required this.status,
    this.teamId = '',
    this.memberNames = const [],
  });

  /// The responder, or for a team entry its leader (the team's case is the
  /// leader's case).
  final String responderId;

  /// The responder's name, or the team's name for a team entry.
  final String name;

  /// Second line, driven by the live report status, e.g.
  /// "Dispatched • RPT-20261114-68893" or "Available • Paramedic".
  final String detail;
  final DispatchQueueStatus status;

  /// `teams/{teamID}` when this entry stands for a whole team, '' for a single
  /// responder.
  final String teamId;

  /// Team entries only: the members the entry covers (on the call, or ready to
  /// go), leader first, for the tile's tooltip.
  final List<String> memberNames;

  bool get isTeam => teamId.isNotEmpty;
}

/// The queue bucket for a unit sent to a report whose status (as this
/// station sees it: the station's own response) is [reportStatus]. Null means
/// the report is not in the list.
DispatchQueueStatus dispatchQueueStatusFor(ReportStatus? reportStatus) {
  switch (reportStatus) {
    case ReportStatus.dispatched:
      return DispatchQueueStatus.dispatched;
    case ReportStatus.onScene:
      return DispatchQueueStatus.onScene;
    case ReportStatus.pending:
    case ReportStatus.accepted:
    case ReportStatus.held:
    case ReportStatus.resolved:
    case ReportStatus.cancelled:
      return DispatchQueueStatus.onCall;
    case null:
      return DispatchQueueStatus.onCall;
  }
}

/// The wording for a unit on a call, from the live [reportStatus] and the
/// report's [reference] number ('' when unknown).
String dispatchQueueDetailFor(ReportStatus? reportStatus, String reference) {
  final label = switch (reportStatus) {
    ReportStatus.dispatched => 'Dispatched',
    ReportStatus.onScene => 'On Scene',
    ReportStatus.accepted => 'Assigned • awaiting dispatch',
    ReportStatus.pending => 'Assigned • awaiting acceptance',
    ReportStatus.held => 'On hold • higher-priority call',
    ReportStatus.resolved => 'Report resolved • releasing unit',
    ReportStatus.cancelled => 'Report cancelled • releasing unit',
    null => 'On a call',
  };

  final ref = reference.trim();

  return ref.isEmpty ? label : '$label • $ref';
}

/// Units on a call first (dispatched, then on scene, then other call states),
/// then available ones, at most [limit]. Only active responders are
/// considered. Each description follows the live status of the report the
/// unit is sent to, so it changes the moment the response moves from
/// dispatched to on scene to resolved.
///
/// Teams ([teams], the dispatcher's own) are shown as ONE entry named after the
/// team instead of one row per member:
///  * on a call: the team's leader is on an incident that is the team's case
///    (the response carries this team, or, when the report is not in the
///    list, the leader and the member are on the same report). The entry
///    covers every member on that report and follows its live status;
///  * available: nobody is on a case and the leader is dispatchable, which is
///    exactly what dispatching a team requires. It covers the dispatchable
///    members ("3 of 4 ready").
/// A member who is dispatched on their own (not as part of the team's case), or
/// who is dispatchable while the team itself cannot be sent (no leader, or the
/// leader is off duty), still appears as an individual, so nobody who is on a
/// call or free to dispatch drops out of the queue.
List<DispatchQueueEntry> buildDispatchQueue(
  List<ResponderModel> responders,
  List<ReportModel> reports, {
  List<TeamModel> teams = const [],
  int limit = 4,
}) {
  final byId = {for (final report in reports) report.reportID: report};
  final teamsById = {for (final team in teams) team.id: team};
  final entries = <DispatchQueueEntry>[];

  // Active members per known team (partner officers are never on a team).
  final membersByTeam = <String, List<ResponderModel>>{};

  for (final responder in responders) {
    if (!responder.isActive || responder.isPartner) continue;

    if (teamsById.containsKey(responder.teamID)) {
      membersByTeam.putIfAbsent(responder.teamID, () => []).add(responder);
    }
  }

  // Responders already represented by a team entry.
  final covered = <String>{};

  for (final item in membersByTeam.entries) {
    final team = teamsById[item.key]!;
    final members = item.value;
    final leader = members.where((m) => team.isLeader(m.id)).firstOrNull;

    if (leader == null) continue;

    if (leader.isOnIncident) {
      final report = byId[leader.currentReportID];
      final caseTeamId = report?.response?.teamID ?? '';

      // The report is known and was dispatched to someone else's crew or to
      // the leader alone: not a team case.
      final isTeamCase = report == null ||
          report.response == null ||
          caseTeamId == team.id;

      if (!isTeamCase) continue;

      final onCase = members
          .where((m) => m.isOnIncident && m.currentReportID == leader.currentReportID)
          .toList();
      final status = report?.status;

      covered.addAll(onCase.map((m) => m.id));

      entries.add(
        DispatchQueueEntry(
          responderId: leader.id,
          name: team.teamName,
          detail: '${dispatchQueueDetailFor(status, report?.referenceNumber ?? '')}'
              ' • ${_memberCount(onCase.length)}',
          status: dispatchQueueStatusFor(status),
          teamId: team.id,
          memberNames: _namesLeaderFirst(onCase, leader),
        ),
      );
    } else if (leader.isDispatchable) {
      final ready = members.where((m) => m.isDispatchable).toList();

      covered.addAll(ready.map((m) => m.id));

      entries.add(
        DispatchQueueEntry(
          responderId: leader.id,
          name: team.teamName,
          detail: 'Available • ${ready.length} of ${team.memberCount} ready',
          status: DispatchQueueStatus.available,
          teamId: team.id,
          memberNames: _namesLeaderFirst(ready, leader),
        ),
      );
    }
  }

  for (final responder in responders) {
    if (!responder.isActive || covered.contains(responder.id)) continue;

    final name =
        responder.isPartner ? responder.partnerLabel : responder.fullName;

    if (responder.isOnIncident) {
      final report = byId[responder.currentReportID];
      final status = report?.status;

      entries.add(
        DispatchQueueEntry(
          responderId: responder.id,
          name: name,
          detail: dispatchQueueDetailFor(
            status,
            report?.referenceNumber ?? '',
          ),
          status: dispatchQueueStatusFor(status),
        ),
      );
    } else if (responder.isDispatchable) {
      entries.add(
        DispatchQueueEntry(
          responderId: responder.id,
          name: name,
          detail: 'Available • ${responder.role.displayName}',
          status: DispatchQueueStatus.available,
        ),
      );
    }
  }

  entries.sort((a, b) {
    final byStatus = a.status.index.compareTo(b.status.index);

    return byStatus != 0 ? byStatus : a.name.compareTo(b.name);
  });

  return entries.take(limit).toList();
}

String _memberCount(int n) => n == 1 ? '1 member' : '$n members';

/// "Juan Dela Cruz (Leader)", then the others by name.
List<String> _namesLeaderFirst(
  List<ResponderModel> members,
  ResponderModel leader,
) {
  final others = members.where((m) => m.id != leader.id).toList()
    ..sort((a, b) => a.fullName.compareTo(b.fullName));

  return [
    if (members.any((m) => m.id == leader.id)) '${leader.fullName} (Leader)',
    for (final m in others) m.fullName,
  ];
}

/// Null while the responders (or the first teams snapshot) have not arrived,
/// so the queue never flashes individual members before it can group them. If
/// the teams list itself fails to load, the queue falls back to individuals.
final dispatchQueueProvider =
    Provider.autoDispose<List<DispatchQueueEntry>?>((ref) {
  final responders = ref.watch(departmentRespondersProvider).value;
  final teamsLoading = ref.watch(teamProvider.select((s) => s.isLoading));
  final teams = ref.watch(teamProvider.select((s) => s.teams));

  if (responders == null || teamsLoading) return null;

  final reports = ref.watch(reportProvider.select((s) => s.reports));

  return buildDispatchQueue(responders, reports, teams: teams);
});

// ─── Responders on duty ────────────────────────────────────────────────────

enum RosterStatus { onCall, available, standby }

class RosterEntry {
  const RosterEntry({
    required this.responderId,
    required this.name,
    required this.detail,
    required this.status,
  });

  final String responderId;
  final String name;
  final String detail;
  final RosterStatus status;
}

/// Active responders who are on duty; those on a call first, then by name.
List<RosterEntry> buildRoster(List<ResponderModel> responders, {int limit = 4}) {
  final entries = <RosterEntry>[];

  for (final responder in responders) {
    if (!responder.isActive || !responder.isOnDuty) continue;

    final status = responder.isOnIncident
        ? RosterStatus.onCall
        : (responder.isAvailable ? RosterStatus.available : RosterStatus.standby);

    entries.add(
      RosterEntry(
        responderId: responder.id,
        name: responder.isPartner ? responder.partnerLabel : responder.fullName,
        detail: responder.isTeamLeader
            ? '${responder.role.displayName} • Team Leader'
            : responder.role.displayName,
        status: status,
      ),
    );
  }

  entries.sort((a, b) {
    final byStatus = a.status.index.compareTo(b.status.index);

    return byStatus != 0 ? byStatus : a.name.compareTo(b.name);
  });

  return entries.take(limit).toList();
}

/// How many responders are on duty in total (the list above is capped).
int countOnDuty(List<ResponderModel> responders) =>
    responders.where((r) => r.isActive && r.isOnDuty).length;

class RosterSnapshot {
  const RosterSnapshot({required this.entries, required this.totalOnDuty});

  final List<RosterEntry> entries;
  final int totalOnDuty;
}

/// Null while the responders stream has not delivered yet.
final rosterProvider = Provider.autoDispose<RosterSnapshot?>((ref) {
  final responders = ref.watch(departmentRespondersProvider).value;

  if (responders == null) return null;

  return RosterSnapshot(
    entries: buildRoster(responders),
    totalOnDuty: countOnDuty(responders),
  );
});
