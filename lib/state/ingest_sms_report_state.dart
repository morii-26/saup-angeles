import 'package:cloud_firestore/cloud_firestore.dart';

import '/enum/emergency_type.dart';
import '/models/reporter_match.dart';
import '/utils/coordinate_input.dart';
import '/utils/sms_report_helpers.dart';

const _noChange = Object();

/// Shown in the banner, and thrown if a submit is attempted anyway.
const unverifiedReporterWarning =
    'Warning: This reporter/user account is unverified. Report submission '
    'is restricted.';

/// One pre-call guidance question and the dispatcher's answer so far.
/// [answer] is null until the dispatcher picks Yes or No.
class GuidanceDraft {
  final String question;
  final bool? answer;

  const GuidanceDraft({required this.question, this.answer});

  GuidanceDraft withAnswer(bool value) =>
      GuidanceDraft(question: question, answer: value);
}

/// Everything entered on the "Log SMS Report" form. It lives in a provider
/// that outlives the dialog, so a half-finished form can be minimized and
/// resumed (see [minimized]).
class IngestSmsReportState {
  final String referenceNumber;

  /// The dispatcher's own department (never chosen on the form). It decides
  /// the guidance questions and the starting priority.
  final EmergencyType emergencyType;
  final List<GuidanceDraft> guidance;

  // What the dispatcher typed. Kept as text so a draft restores exactly.
  final String landmark;
  final String contactNumber;
  final String latitudeText;
  final String longitudeText;

  // Optional extras copied from the SMS text, kept as typed so a draft
  // restores exactly: the "Date:" line, the "Accuracy:" line, and (police
  // reports only) a description of the suspect.
  final String reportedAtText;
  final String accuracyText;
  final String suspectDescription;

  // Reporter search box (name or user ID) and its suggestions.
  final String reporterQuery;
  final List<ReporterMatch> suggestions;
  final bool isSearching;

  /// The (trimmed) query [suggestions] belong to; null before any search.
  final String? searchedQuery;
  final String? searchError;

  // The linked account: chosen from the suggestions ([reporterPicked]) or
  // found by the contact number.
  final ReporterMatch? matchedReporter;
  final bool reporterPicked;
  final bool isLookingUp;

  /// The (trimmed) number the current [matchedReporter] / no-match result
  /// belongs to; null before any lookup. Lets submit know if it is stale.
  final String? lookedUpNumber;
  final String? lookupError;

  /// True while the form is minimized to the draft dock.
  final bool minimized;

  final bool isSubmitting;
  final String? errorMessage;

  const IngestSmsReportState({
    required this.referenceNumber,
    required this.emergencyType,
    required this.guidance,
    this.landmark = '',
    this.contactNumber = '',
    this.latitudeText = '',
    this.longitudeText = '',
    this.reportedAtText = '',
    this.accuracyText = '',
    this.suspectDescription = '',
    this.reporterQuery = '',
    this.suggestions = const [],
    this.isSearching = false,
    this.searchedQuery,
    this.searchError,
    this.matchedReporter,
    this.reporterPicked = false,
    this.isLookingUp = false,
    this.lookedUpNumber,
    this.lookupError,
    this.minimized = false,
    this.isSubmitting = false,
    this.errorMessage,
  });

  bool get allQuestionsAnswered => guidance.every((g) => g.answer != null);

  /// A registered account is linked and it is NOT verified (pending or
  /// rejected). The form is then locked and cannot be submitted. A guest
  /// (no account, so nothing to verify) is never restricted.
  bool get isReporterRestricted {
    final match = matchedReporter;

    return match != null && !match.isVerified;
  }

  /// The pin built from the two boxes, or null until both are valid numbers.
  GeoPoint? get location {
    final lat = parseLatitude(latitudeText);
    final lng = parseLongitude(longitudeText);

    if (lat == null || lng == null) return null;

    return GeoPoint(lat, lng);
  }

  /// The date and time of the SMS, or null when blank / unreadable.
  DateTime? get reportedAt => parseSmsDateTime(reportedAtText);

  /// The GPS accuracy in metres, or null when blank / unreadable.
  double? get accuracyMeters => parseAccuracyMeters(accuracyText);

  /// True once anything has been entered (decides whether closing the form
  /// asks "Discard this report?").
  bool get hasContent =>
      reporterQuery.trim().isNotEmpty ||
      landmark.trim().isNotEmpty ||
      contactNumber.trim().isNotEmpty ||
      latitudeText.trim().isNotEmpty ||
      longitudeText.trim().isNotEmpty ||
      reportedAtText.trim().isNotEmpty ||
      accuracyText.trim().isNotEmpty ||
      suspectDescription.trim().isNotEmpty ||
      guidance.any((g) => g.answer != null);

  IngestSmsReportState copyWith({
    String? referenceNumber,
    EmergencyType? emergencyType,
    List<GuidanceDraft>? guidance,
    String? landmark,
    String? contactNumber,
    String? latitudeText,
    String? longitudeText,
    String? reportedAtText,
    String? accuracyText,
    String? suspectDescription,
    String? reporterQuery,
    List<ReporterMatch>? suggestions,
    bool? isSearching,
    Object? searchedQuery = _noChange,
    Object? searchError = _noChange,
    Object? matchedReporter = _noChange,
    bool? reporterPicked,
    bool? isLookingUp,
    Object? lookedUpNumber = _noChange,
    Object? lookupError = _noChange,
    bool? minimized,
    bool? isSubmitting,
    Object? errorMessage = _noChange,
  }) {
    return IngestSmsReportState(
      referenceNumber: referenceNumber ?? this.referenceNumber,
      emergencyType: emergencyType ?? this.emergencyType,
      guidance: guidance ?? this.guidance,
      landmark: landmark ?? this.landmark,
      contactNumber: contactNumber ?? this.contactNumber,
      latitudeText: latitudeText ?? this.latitudeText,
      longitudeText: longitudeText ?? this.longitudeText,
      reportedAtText: reportedAtText ?? this.reportedAtText,
      accuracyText: accuracyText ?? this.accuracyText,
      suspectDescription: suspectDescription ?? this.suspectDescription,
      reporterQuery: reporterQuery ?? this.reporterQuery,
      suggestions: suggestions ?? this.suggestions,
      isSearching: isSearching ?? this.isSearching,
      searchedQuery: identical(searchedQuery, _noChange)
          ? this.searchedQuery
          : searchedQuery as String?,
      searchError: identical(searchError, _noChange)
          ? this.searchError
          : searchError as String?,
      matchedReporter: identical(matchedReporter, _noChange)
          ? this.matchedReporter
          : matchedReporter as ReporterMatch?,
      reporterPicked: reporterPicked ?? this.reporterPicked,
      isLookingUp: isLookingUp ?? this.isLookingUp,
      lookedUpNumber: identical(lookedUpNumber, _noChange)
          ? this.lookedUpNumber
          : lookedUpNumber as String?,
      lookupError: identical(lookupError, _noChange)
          ? this.lookupError
          : lookupError as String?,
      minimized: minimized ?? this.minimized,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      errorMessage: identical(errorMessage, _noChange)
          ? this.errorMessage
          : errorMessage as String?,
    );
  }
}
