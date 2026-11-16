import 'dart:math';
import '/providers/clock_provider.dart';
import '/services/clock/app_clock.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/audit/audit_log_entry.dart';
import '/repositories/admin/audit_log_repository.dart';
import '/repositories/admin/firestore_audit_log_repository.dart';
import '/state/admin/audit_log_state.dart';
import '/viewmodels/admin/audit_log_viewmodel.dart';
import 'dispatcher_admin_provider.dart';
import 'global_report_provider.dart';

final auditLogRepositoryProvider = Provider<AuditLogRepository>((ref) {
  return FirestoreAuditLogRepository();
});

final auditLogsProvider = StreamProvider<List<AuditLogEntry>>((ref) {
  return ref
      .watch(auditLogRepositoryProvider)
      .watchRecent(within: kAuditVisibleWindow);
});

/// "Now", refreshed every minute, so an entry drops off the screen as soon as
/// it turns 24 hours old instead of waiting for the next stream update.
final auditClockProvider = StreamProvider<DateTime>((ref) async* {
  // Restart straight away when the person changes the app clock.
  ref.watch(clockRevisionProvider);

  yield AppClock.now();
  yield* Stream.periodic(const Duration(minutes: 1), (_) => AppClock.now());
});

final auditLogViewModelProvider =
    NotifierProvider<AuditLogViewModel, AuditLogState>(
  AuditLogViewModel.new,
);

/// uid -> display name, for entries written before `metadata.actorName`
/// existed (e.g. by the mobile app). Dispatchers and citizens only.
final auditActorNamesProvider = Provider<Map<String, String>>((ref) {
  final names = {...ref.watch(reporterNamesProvider)};

  for (final d in ref.watch(dispatcherAccountsProvider).value ?? const []) {
    names[d.uid] = d.fullName;
  }

  return names;
});

/// Entries matching the active filters (newest first, as streamed).
final filteredAuditLogsProvider = Provider<List<AuditLogEntry>>((ref) {
  final all = ref.watch(auditLogsProvider).value ?? const <AuditLogEntry>[];
  final f = ref.watch(auditLogViewModelProvider);
  final names = ref.watch(auditActorNamesProvider);
  final q = f.query.trim().toLowerCase();

  // Nothing older than the selected window (never more than 24 hours) is
  // shown. Entries still waiting for their server timestamp count as new.
  final now = ref.watch(auditClockProvider).value ?? AppClock.now();
  final windowStart = now.subtract(f.window.duration);

  return all.where((e) {
    if (f.category != null && e.category != f.category) return false;
    if (f.action != null && e.action != f.action) return false;
    if (f.actorType != null && e.actorType != f.actorType) return false;
    if (f.source != null && e.source != f.source) return false;

    final at = e.createdAt;
    if (at != null && at.isBefore(windowStart)) return false;

    if (q.isEmpty) return true;

    final name = e.actorName.isNotEmpty ? e.actorName : names[e.actorId] ?? '';

    return name.toLowerCase().contains(q) ||
        e.actorId.toLowerCase().contains(q) ||
        e.action.toLowerCase().contains(q) ||
        (e.targetId ?? '').toLowerCase().contains(q) ||
        (e.referenceNumber ?? '').toLowerCase().contains(q);
  }).toList();
});

class AuditLogPage {
  final List<AuditLogEntry> items;
  final int currentPage;
  final int totalPages;
  final int totalItems;
  final int startIndex;
  final int endIndex;

  const AuditLogPage({
    required this.items,
    required this.currentPage,
    required this.totalPages,
    required this.totalItems,
    required this.startIndex,
    required this.endIndex,
  });

  bool get hasPrevious => currentPage > 0;
  bool get hasNext => currentPage < totalPages - 1;
}

final auditLogPageProvider = Provider<AuditLogPage>((ref) {
  final all = ref.watch(filteredAuditLogsProvider);
  final f = ref.watch(auditLogViewModelProvider);

  final totalPages = max(1, (all.length / f.pageSize).ceil());
  final page = f.page.clamp(0, totalPages - 1);
  final start = page * f.pageSize;
  final end = min(start + f.pageSize, all.length);

  return AuditLogPage(
    items: all.sublist(start, end),
    currentPage: page,
    totalPages: totalPages,
    totalItems: all.length,
    startIndex: all.isEmpty ? 0 : start + 1,
    endIndex: end,
  );
});
