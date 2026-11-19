import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart';

import '/repositories/firestore_reporter_repository.dart';
import '/repositories/reporter_repository.dart';
import '/enum/emergency_type.dart';
import '/enum/fire_type.dart';
import '/enum/report_status.dart';
import '/models/forward_report_result.dart';
import '/enum/report_priority.dart';
import '/models/prank_flag_result.dart';
import '/models/report_model.dart';
import '/repositories/firestore_report_repository.dart';
import '/providers/auth_provider.dart';
import '/repositories/report_repository.dart';
import '/state/report_state.dart';

// Nullable now — no longer throws when there's no signed-in dispatcher.
// A thrown exception here used to permanently poison ReportViewModel.build(),
// since a Notifier whose build() throws re-throws on every subsequent
// read of `state`. Returning null lets downstream code just branch on it.
final reportRepositoryProvider = Provider<ReportRepository?>((ref) {
  final dispatcher = ref.watch(currentDispatcherProvider);

  if (dispatcher == null) {
    return null;
  }

  return FirestoreReportRepository(
    department: dispatcher.department,
    serviceID: dispatcher.assignedAgencyID,
    serviceName: dispatcher.assignedAgencyName,
  );
});

final reporterRepositoryProvider = Provider<ReporterRepository>((ref) {
  return FirestoreReporterRepository();
});

final reportProvider = NotifierProvider<ReportViewModel, ReportState>(
  ReportViewModel.new,
);

/// A single report by ID, live from the stream. Used by the detail dialog
/// so it reflects status changes (e.g. pending -> accepted) as they land.
/// Deliberately reads raw, unfiltered state — a report you're already
/// looking at shouldn't disappear because it stops matching a filter.
final reportByIdProvider =
    Provider.family<ReportModel?, String>((ref, reportID) {
  final reports = ref.watch(reportProvider.select((s) => s.reports));

  for (final report in reports) {
    if (report.reportID == reportID) return report;
  }

  return null;
});

class ReportViewModel extends Notifier<ReportState> {
  ReportRepository? _repository;
  ReporterRepository? _reporterRepository;

  StreamSubscription? _reportsSubscription;

  @override
  ReportState build() {
    final dispatcher = ref.watch(currentDispatcherProvider);

    ref.onDispose(() {
      _reportsSubscription?.cancel();
    });

    if (dispatcher == null) {
      // No authenticated dispatcher (e.g. mid sign-out or before sign-in):
      // tear down any live subscription and fall back to an inert state
      // instead of throwing.
      _reportsSubscription?.cancel();
      _reportsSubscription = null;
      _repository = null;
      _reporterRepository = null;
      return const ReportState();
    }

    _repository = ref.watch(reportRepositoryProvider);
    _reporterRepository = ref.watch(reporterRepositoryProvider);

    return const ReportState();
  }

  List<ReportModel> get activeReports {
    return state.reports
        .where((report) => report.status != ReportStatus.resolved)
        .toList();
  }

  /// Loads reporters (users) into state so views can show names.
  /// Failures are logged and swallowed on purpose: the reports table still
  /// works without names (rows fall back to a short user ID).
  Future<void> _loadReporters() async {
    final reporterRepository = _reporterRepository;

    if (reporterRepository == null) return;

    try {
      final reporters = await reporterRepository.getReporters();

      state = state.copyWith(reporters: reporters);
    } catch (e, stackTrace) {
      debugPrint('[REPORTS] Failed to load reporters: $e');
      debugPrint('$stackTrace');
    }
  }

  Future<void> loadReports() async {
    final repository = _repository;

    if (repository == null) {
      // No dispatcher/repository available — nothing to load.
      return;
    }

    state = state.copyWith(
      isLoading: true,
      errorMessage: null,
    );

    try {
      final reports = await repository.getReports();

      state = state.copyWith(
        reports: reports,
        isLoading: false,
        errorMessage: null,
      );

      await _loadReporters();
    } catch (e, stackTrace) {
      debugPrint('[REPORTS] Failed to load reports: $e');
      debugPrint('$stackTrace');

      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Failed to load reports: $e',
      );
    }
  }

  void watchReports() {
    final repository = _repository;

    if (repository == null) {
      // No dispatcher/repository available — nothing to watch.
      return;
    }

    _reportsSubscription?.cancel();

    state = state.copyWith(isLoading: true, errorMessage: null);

    // Fire-and-forget: reporter names arrive whenever they arrive; rows
    // show a fallback until then.
    unawaited(_loadReporters());

    _reportsSubscription = repository.watchReports().listen(
      (reports) {
        state = state.copyWith(
          reports: reports,
          isLoading: false,
          errorMessage: null,
        );
      },
      onError: (error) {
        state = state.copyWith(
          isLoading: false,
          errorMessage: 'Failed to watch reports.',
        );
      },
    );
  }

  Future<void> updateReport(ReportModel report) async {
    final repository = _repository;

    if (repository == null) {
      const message = 'No repository available.';
      state = state.copyWith(errorMessage: message);
      throw StateError(message);
    }

    try {
      await repository.updateReport(report);

      state = state.copyWith(errorMessage: null);
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to update report.');
      rethrow;
    }
  }

  /// Dispatcher accepts a pending report (pending -> accepted).
  ///
  /// Returns `true` if this call accepted it, `false` if the report was no
  /// longer pending (e.g. another dispatcher already handled it). Throws on
  /// failure, so callers can `await` and reflect success/failure in the UI.
  /// The live stream from [watchReports] updates `state.reports` itself.
  Future<bool> acceptReport(ReportModel report) async {
    final repository = _repository;

    if (repository == null) {
      const message = 'No repository available.';
      state = state.copyWith(errorMessage: message);
      throw StateError(message);
    }

    try {
      final accepted = await repository.acceptReport(report.reportID);

      state = state.copyWith(errorMessage: null);

      return accepted;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to accept report.');
      rethrow;
    }
  }

  /// Closes this station's response without dispatching anyone (see
  /// ReportRepository.closeResponseWithoutDispatch). Returns `false` when the
  /// response had already moved on. The live stream updates `state.reports`.
  Future<bool> closeResponseWithoutDispatch(String reportId) async {
    final repository = _repository;

    if (repository == null) {
      const message = 'No repository available.';
      state = state.copyWith(errorMessage: message);
      throw StateError(message);
    }

    try {
      final closed = await repository.closeResponseWithoutDispatch(reportId);

      state = state.copyWith(errorMessage: null);

      return closed;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to close the response.');
      rethrow;
    }
  }

  /// Reopens this station's resolved response (see
  /// ReportRepository.reopenResponse). Returns `false` when it wasn't
  /// resolved any more.
  Future<bool> reopenResponse(String reportId) async {
    final repository = _repository;

    if (repository == null) {
      const message = 'No repository available.';
      state = state.copyWith(errorMessage: message);
      throw StateError(message);
    }

    try {
      final reopened = await repository.reopenResponse(reportId);

      state = state.copyWith(errorMessage: null);

      return reopened;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to reopen the response.');
      rethrow;
    }
  }

  /// Puts this station's response on hold (see ReportRepository.holdResponse).
  /// Returns `false` when it was no longer accepted or dispatched.
  Future<bool> holdResponse(String reportId) async {
    final repository = _repository;

    if (repository == null) {
      const message = 'No repository available.';
      state = state.copyWith(errorMessage: message);
      throw StateError(message);
    }

    try {
      final held = await repository.holdResponse(reportId);

      state = state.copyWith(errorMessage: null);

      return held;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to put the report on hold.');
      rethrow;
    }
  }

  /// Resumes this station's held response (see
  /// ReportRepository.resumeResponse). Returns `false` when it wasn't held
  /// any more; throws ResponderUnavailableException while the responder is
  /// still busy elsewhere.
  Future<bool> resumeResponse(String reportId) async {
    final repository = _repository;

    if (repository == null) {
      const message = 'No repository available.';
      state = state.copyWith(errorMessage: message);
      throw StateError(message);
    }

    try {
      final resumed = await repository.resumeResponse(reportId);

      state = state.copyWith(errorMessage: null);

      return resumed;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to resume the report.');
      rethrow;
    }
  }

  /// Dispatcher-adjustable priority. Writes only the `priority` field via
  /// FirestoreReportRepository.updateReportPriority (a partial update), not
  /// updateReport(), so this can't clobber a concurrent status/dispatch
  /// change landing elsewhere while this call is in flight. The live stream
  /// from [watchReports] reflects the new priority once it lands.
  Future<void> updatePriority(
    String reportId,
    ReportPriorityEnum priority,
  ) async {
    final repository = _repository;

    if (repository == null) {
      const message = 'No repository available.';
      state = state.copyWith(errorMessage: message);
      throw StateError(message);
    }

    try {
      await repository.updateReportPriority(reportId, priority);

      state = state.copyWith(errorMessage: null);
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to update priority.');
      rethrow;
    }
  }

  /// Dispatcher correction of a misreported fire type. Writes only the
  /// `fireType` field (a partial update, like [updatePriority]); the live
  /// report stream shows the new value once it lands, in every open dialog and
  /// table. Throws on failure so the dialog can tell the dispatcher.
  Future<void> updateFireType(String reportId, FireTypeEnum fireType) async {
    final repository = _repository;

    if (repository == null) {
      const message = 'No repository available.';
      state = state.copyWith(errorMessage: message);
      throw StateError(message);
    }

    try {
      await repository.updateReportFireType(reportId, fireType);

      state = state.copyWith(errorMessage: null);
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to update the fire type.');
      rethrow;
    }
  }

  /// Forwards the incident to another service at a chosen station (see
  /// ReportRepository.forwardReport). Throws on failure, so the dialog can
  /// show why; a FirebaseFunctionsException keeps its `.code`. The live
  /// streams pick up the new response and the report's secondaryServices.
  Future<ForwardReportResult> forwardReport({
    required String reportId,
    required EmergencyType service,
    required String agencyId,
  }) async {
    final repository = _repository;

    if (repository == null) {
      const message = 'No repository available.';
      state = state.copyWith(errorMessage: message);
      throw StateError(message);
    }

    try {
      final result = await repository.forwardReport(
        reportId: reportId,
        service: service,
        agencyId: agencyId,
      );

      state = state.copyWith(errorMessage: null);

      return result;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to forward the report.');
      rethrow;
    }
  }

  /// Flags or un-flags a report as a prank and applies the reporter's strike
  /// (see ReportRepository.setReportPrankFlag). Throws on failure, so the
  /// dialog can reflect it; a FirebaseFunctionsException keeps its `.code`.
  /// The live stream from [watchReports] flips the report's `isPrank` once
  /// the Cloud Function has committed, which is what updates the dialog.
  Future<PrankFlagResult> setPrankFlag(
    String reportId, {
    required bool isPrank,
    String? reason,
  }) async {
    final repository = _repository;

    if (repository == null) {
      const message = 'No repository available.';
      state = state.copyWith(errorMessage: message);
      throw StateError(message);
    }

    try {
      final result = await repository.setReportPrankFlag(
        reportId,
        isPrank: isPrank,
        reason: reason,
      );

      state = state.copyWith(errorMessage: null);

      return result;
    } catch (e) {
      state = state.copyWith(
        errorMessage: 'Failed to update the prank flag.',
      );
      rethrow;
    }
  }
}