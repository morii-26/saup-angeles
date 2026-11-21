import 'dart:async';
import '/services/clock/app_clock.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/emergency_type.dart';
import '/enum/report_status.dart';
import '/enum/report_priority.dart';
import '/enum/report_type.dart';
import '/models/audit/audit_action.dart';
import '/models/audit/audit_constants.dart';
import '/models/guidance_answer_model.dart';
import '/models/report_model.dart';
import '/models/reporter_match.dart';
import '/providers/audit_provider.dart';
import '/providers/auth_provider.dart';
import '/providers/reporter_directory_provider.dart';
import '/state/ingest_sms_report_state.dart';
import '/utils/audit/report_audit_metadata.dart';
import '/utils/duplicate_report_finder.dart';
import '/utils/phone_number.dart';
import '/utils/reporter_search.dart';
import '/utils/sms_report_helpers.dart';
import '/viewmodels/reports_viewmodel.dart'
    show reportProvider, reportRepositoryProvider, reporterRepositoryProvider;

/// Backs the "Log SMS Report" form and its minimized draft.
///
/// The incident type and agency are never chosen on the form: the report
/// takes the signed-in dispatcher's own department and agency, so it always
/// appears in their Live Incidents list.
class IngestSmsReportViewModel extends Notifier<IngestSmsReportState> {
  // Guard against out-of-order results while the dispatcher keeps typing.
  int _lookupRun = 0;
  int _searchRun = 0;
  Timer? _searchTimer;

  @override
  IngestSmsReportState build() {
    // Invalidate in-flight work when the draft is reset.
    ref.onDispose(() {
      _lookupRun++;
      _searchRun++;
      _searchTimer?.cancel();
    });

    // A draft belongs to the dispatcher who started it: signing in as
    // someone else starts clean. (Only the uid is watched, so a profile
    // photo change does not wipe a draft.)
    ref.watch(currentDispatcherProvider.select((d) => d?.uid));

    // Live reporter directory: the suggestions are recomputed whenever it
    // changes (it finishes loading, or an account is created or edited).
    ref.listen(reporterDirectoryProvider, (_, next) {
      if (next.hasValue) _refreshSuggestions();
    });

    final department =
        ref.read(currentDispatcherProvider)?.department ?? EmergencyType.medical;

    return IngestSmsReportState(
      referenceNumber: generateReferenceNumber(),
      emergencyType: department,
      guidance: _questionsFor(department),
    );
  }

  static List<GuidanceDraft> _questionsFor(EmergencyType type) => [
        for (final q in preCallGuidanceQuestions[type] ?? const <String>[])
          GuidanceDraft(question: q),
      ];

  // ─── Draft lifecycle ─────────────────────────────────────────────────────

  /// The form was minimized: keep everything, show the dock.
  void minimize() => state = state.copyWith(minimized: true);

  /// The form is open again: hide the dock.
  void resume() {
    if (state.minimized) state = state.copyWith(minimized: false);
  }

  /// Throws the draft away and starts a fresh one (new reference number).
  void discard() => ref.invalidateSelf();

  // ─── Fields ──────────────────────────────────────────────────────────────

  void setLandmark(String value) => state = state.copyWith(landmark: value);

  void setLatitudeText(String value) =>
      state = state.copyWith(latitudeText: value);

  void setLongitudeText(String value) =>
      state = state.copyWith(longitudeText: value);

  void setReportedAtText(String value) =>
      state = state.copyWith(reportedAtText: value);

  void setAccuracyText(String value) =>
      state = state.copyWith(accuracyText: value);

  void setSuspectDescription(String value) =>
      state = state.copyWith(suspectDescription: value);

  void setCoordinates(String latitude, String longitude) => state =
      state.copyWith(latitudeText: latitude, longitudeText: longitude);

  void setAnswer(int index, bool answer) {
    if (index < 0 || index >= state.guidance.length) return;

    final updated = [...state.guidance];
    updated[index] = updated[index].withAnswer(answer);

    state = state.copyWith(guidance: updated);
  }

  // ─── Reporter search (name or user ID) ───────────────────────────────────

  /// The search box changed. Typing over a picked reporter unlinks it.
  void setReporterQuery(String text) {
    final picked = state.matchedReporter;

    if (state.reporterPicked && picked != null && text == picked.displayLabel) {
      state = state.copyWith(reporterQuery: text);
      return;
    }

    _searchTimer?.cancel();
    final run = ++_searchRun;

    final unlink = state.reporterPicked;

    state = state.copyWith(
      reporterQuery: text,
      suggestions: const [],
      isSearching: false,
      searchedQuery: null,
      searchError: null,
      reporterPicked: false,
      matchedReporter: unlink ? null : state.matchedReporter,
      lookedUpNumber: unlink ? null : state.lookedUpNumber,
    );

    if (text.trim().length < 2) return;

    // Searching the loaded directory is instant, so it needs only a short
    // debounce; before it has loaded, a server query gets the longer one.
    final ready = ref.read(reporterDirectoryProvider).hasValue;

    _searchTimer = Timer(
      Duration(milliseconds: ready ? 120 : 350),
      () => _search(text.trim(), run),
    );
  }

  /// Re-runs the current search against fresh directory data. Does nothing
  /// unless the dispatcher is mid-search (a query typed, nothing picked yet).
  void _refreshSuggestions() {
    final query = state.reporterQuery.trim();

    if (state.reporterPicked || query.length < 2) return;

    _searchTimer?.cancel();
    _search(query, ++_searchRun);
  }

  /// Local search when the directory is loaded; otherwise the server prefix
  /// search (user ID from 2 characters, names as before).
  Future<List<ReporterMatch>> _runSearch(String query) async {
    final directory = ref.read(reporterDirectoryProvider).value;

    if (directory != null) {
      return searchReporterDirectory<ReporterMatch>(
        directory,
        query,
        uidOf: (m) => m.uid,
        nameOf: (m) => m.fullName,
        contactOf: (m) => m.contactNumber,
      );
    }

    return ref.read(reporterRepositoryProvider).searchReporters(query);
  }

  Future<void> _search(String query, int run) async {
    if (run != _searchRun) return;

    final local = ref.read(reporterDirectoryProvider).hasValue;

    // No spinner for an instant local search (it would only flicker).
    if (!local) state = state.copyWith(isSearching: true, searchError: null);

    try {
      final results = await _runSearch(query);

      if (run != _searchRun) return;

      // The typed text IS one account's user ID (a pasted ID): there is
      // nothing to choose between, so link it exactly as clicking the
      // suggestion would. A name can match several people and is always
      // picked from the list.
      final exact = results.where((m) => m.uid == query);

      if (exact.isNotEmpty) {
        selectReporter(exact.first);
        return;
      }

      state = state.copyWith(
        suggestions: results,
        isSearching: false,
        searchedQuery: query,
        searchError: null,
      );
    } catch (e, stackTrace) {
      debugPrint('[LOG SMS] Reporter search failed: $e');
      debugPrint('$stackTrace');

      if (run != _searchRun) return;

      state = state.copyWith(
        suggestions: const [],
        isSearching: false,
        searchedQuery: query,
        searchError: 'Could not search users. Type the contact number instead.',
      );
    }
  }

  /// Enter in the search box: pick the top suggestion (the best match), the
  /// keyboard equivalent of clicking it. Does nothing while there is nothing
  /// to pick.
  void selectFirstSuggestion() {
    if (state.reporterPicked || state.suggestions.isEmpty) return;

    selectReporter(state.suggestions.first);
  }

  /// A suggestion was chosen: link the account and fill the contact number
  /// from it (an already-typed number is kept when the account has none).
  void selectReporter(ReporterMatch match) {
    _searchTimer?.cancel();
    _searchRun++;
    _lookupRun++;

    final contact = match.contactNumber.isNotEmpty
        ? match.contactNumber
        : state.contactNumber;

    state = state.copyWith(
      matchedReporter: match,
      reporterPicked: true,
      reporterQuery: match.displayLabel,
      suggestions: const [],
      isSearching: false,
      searchedQuery: null,
      searchError: null,
      contactNumber: contact,
      lookedUpNumber: contact.trim().isEmpty ? null : contact.trim(),
      lookupError: null,
      isLookingUp: false,
    );
  }

  /// Unlinks the account and empties the search box (the contact number is
  /// left alone).
  void clearReporter() {
    _searchTimer?.cancel();
    _searchRun++;

    state = state.copyWith(
      reporterQuery: '',
      suggestions: const [],
      isSearching: false,
      searchedQuery: null,
      searchError: null,
      matchedReporter: null,
      reporterPicked: false,
      lookedUpNumber: null,
      lookupError: null,
    );
  }

  // ─── Contact number lookup ───────────────────────────────────────────────

  /// The number changed. A reporter picked from the search stays linked (the
  /// SMS may come from a different number than the one on the account);
  /// otherwise any earlier match belonged to a different number.
  void setContactNumber(String raw) {
    if (state.reporterPicked || raw.trim() == state.lookedUpNumber) {
      state = state.copyWith(contactNumber: raw);
      return;
    }

    _lookupRun++; // drop any lookup still in flight
    state = state.copyWith(
      contactNumber: raw,
      matchedReporter: null,
      lookedUpNumber: null,
      lookupError: null,
      isLookingUp: false,
    );
  }

  /// Looks the number up in `users` and links the account if there is one
  /// (the search box then shows its name). No match, or a failed lookup,
  /// leaves a guest report (empty userID); the dispatcher can still submit.
  Future<void> lookupContact(String raw) async {
    final number = raw.trim();

    if (state.reporterPicked) return;
    if (!looksLikePhoneNumber(number)) return;
    if (number == state.lookedUpNumber && !state.isLookingUp) return;

    final run = ++_lookupRun;

    state = state.copyWith(isLookingUp: true, lookupError: null);

    try {
      final match = await ref
          .read(reporterRepositoryProvider)
          .findByContactNumber(contactNumberVariants(number));

      if (run != _lookupRun) return;

      state = state.copyWith(
        matchedReporter: match,
        lookedUpNumber: number,
        isLookingUp: false,
        reporterQuery: match?.fullName.isNotEmpty == true
            ? match!.fullName
            : state.reporterQuery,
        suggestions: match == null ? state.suggestions : const [],
      );
    } catch (e, stackTrace) {
      debugPrint('[LOG SMS] Reporter lookup failed: $e');
      debugPrint('$stackTrace');

      if (run != _lookupRun) return;

      state = state.copyWith(
        matchedReporter: null,
        lookedUpNumber: number,
        isLookingUp: false,
        lookupError:
            'Could not check for an account. It will be filed as a guest report.',
      );
    }
  }

  // ─── Same incident? ──────────────────────────────────────────────────────

  /// The reporter's earlier report that this one is probably a repeat of, or
  /// null. Looks only at the signed-in dispatcher's live queue, which is all
  /// the dashboard may read, and only for a linked account: the server folds a
  /// repeat into an earlier report of the SAME account, so a guest (no
  /// account) can never be matched.
  ///
  /// Call it once the form is valid (every question answered, a location).
  ReportModel? findDuplicate() {
    final reporter = state.matchedReporter;
    final point = state.location;

    if (reporter == null || point == null) return null;

    final type =
        ref.read(currentDispatcherProvider)?.department ?? state.emergencyType;
    final routing = deriveSmsRouting(
      type,
      [for (final g in state.guidance) g.answer],
    );

    return DuplicateReportFinder.find(
      reports: ref.read(reportProvider).reports,
      userID: reporter.uid,
      type: type,
      location: point,
      urgent: routing.priority.index >= ReportPriorityEnum.high.index,
    );
  }

  // ─── Submit ──────────────────────────────────────────────────────────────

  /// Builds the report from the form and writes it to `reports`. Returns the
  /// reference number on success and resets the draft. On failure it records
  /// [state.errorMessage] and rethrows, like the other ViewModel writes.
  ///
  /// [sameIncidentAs] / [confirmedNewIncident] carry the dispatcher's answer
  /// to "is this the same incident?" (see [findDuplicate]); the routing
  /// function folds the report into that earlier one, or never does.
  Future<String> submit({
    String? sameIncidentAs,
    bool confirmedNewIncident = false,
  }) async {
    final repository = ref.read(reportRepositoryProvider);
    final audit = ref.read(auditLoggerProvider);
    final dispatcher = ref.read(currentDispatcherProvider);

    if (repository == null) {
      const message = 'No repository available.';
      state = state.copyWith(errorMessage: message);
      throw StateError(message);
    }

    state = state.copyWith(isSubmitting: true, errorMessage: null);

    try {
      if (!state.allQuestionsAnswered) {
        throw StateError('Answer every pre-call guidance question first.');
      }

      final point = state.location;

      if (point == null) {
        throw StateError('Drop a pin on the map to mark where it happened.');
      }

      // Optional extras: blank is fine, but a filled box must be readable, so
      // a typo is never silently dropped from an emergency report.
      final dateError = smsDateTimeError(state.reportedAtText);
      if (dateError != null) throw StateError('Date and time: $dateError');

      final accError = accuracyError(state.accuracyText);
      if (accError != null) throw StateError('Location accuracy: $accError');

      if (state.contactNumber.replaceAll(RegExp(r'\D'), '').length < 7) {
        throw StateError('Enter the reporter\'s contact number.');
      }

      // Make sure the reporter match belongs to the number in the field now
      // (the dispatcher may click Submit mid-lookup). No-op for a reporter
      // picked from the search.
      await lookupContact(state.contactNumber);

      // The lookup above may just have linked an unverified account, and a
      // submit must never get past this point for one, whatever the UI did.
      if (state.isReporterRestricted) {
        throw StateError(unverifiedReporterWarning);
      }

      // Collisions are ~1 in a million per day, but a duplicate reference
      // number on an emergency report is worth one cheap read to rule out.
      var reference = state.referenceNumber;
      try {
        for (var attempt = 0;
            attempt < 3 && await repository.referenceNumberExists(reference);
            attempt++) {
          reference = generateReferenceNumber();
        }
      } catch (e) {
        // Best effort: if security rules or the network block this read,
        // still file the report rather than losing an emergency.
        debugPrint('[LOG SMS] Reference number check skipped: $e');
      }

      final match = state.matchedReporter;
      // Department and agency come from the signed-in dispatcher, never from
      // the form.
      final type = dispatcher?.department ?? state.emergencyType;

      // Priority and the extra services to alert come from the answers. An
      // SMS carries no secondary services of its own, so unless they are
      // written here none are ever added (see the incident/response split).
      final routing = deriveSmsRouting(
        type,
        [for (final g in state.guidance) g.answer],
      );

      final report = ReportModel(
        additionalInformation: '',
        // The dispatcher's own station is kept for the primary response.
        serviceID: dispatcher?.assignedAgencyID ?? '',
        attachments: const [],
        createdAt: AppClock.realNow(), // replaced by serverTimestamp in the repo
        description: '',
        location: point,
        referenceNumber: reference,
        reportID: '', // replaced by the generated document ID in the repo
        status: ReportStatus.pending,
        emergencyType: type,
        reportType: ReportType.sms,
        userID: match?.uid ?? '',
        victims: const [],
        guidanceAnswers: [
          for (final g in state.guidance)
            GuidanceAnswerModel(question: g.question, answer: g.answer!),
        ],
        priority: routing.priority,
        secondaryServices: routing.secondaryServices,
        contactNumber: state.contactNumber.trim(),
        reporterName: match?.fullName ?? '',
        source: 'sms',
        landmark: state.landmark.trim(),
        reportedAt: state.reportedAt,
        locationAccuracy: state.accuracyMeters,
        // The suspect box only exists on a police report.
        suspectDescription: type == EmergencyType.police
            ? state.suspectDescription.trim()
            : '',
        sameIncidentAs: sameIncidentAs,
        confirmedNewIncident: confirmedNewIncident,
      );

      final reportId = await repository.createReport(report);

      unawaited(
        audit.log(
          action: AuditAction.reportCreateSms,
          actorType: AuditActorType.dispatcher,
          actorName: dispatcher?.fullName,
          targetId: reportId,
          targetType: AuditTargetType.report,
          metadata: reportAuditMetadata(report),
        ),
      );

      // Done: the next "Log SMS Report" starts with an empty form.
      ref.invalidateSelf();

      return reference;
    } catch (e, stackTrace) {
      debugPrint('[LOG SMS] submit failed: $e');
      debugPrint('$stackTrace');

      state = state.copyWith(
        isSubmitting: false,
        errorMessage: 'Failed to create the report: $e',
      );
      rethrow;
    }
  }
}
