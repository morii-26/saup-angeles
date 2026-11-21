import 'package:cloud_firestore/cloud_firestore.dart';

import '/enum/emergency_type.dart';
import '/enum/fire_type.dart';
import '/enum/police_concern_type.dart';
import '/enum/report_priority.dart';
import '/utils/coordinate_input.dart';
import '/utils/walk_in_report_helpers.dart';

const _noChange = Object();

/// Everything entered on the "Log Walk-in Report" form.
///
/// A walk-in is someone who reported in person at the station instead of
/// through the app, so the reporter is always a guest (no account is linked).
class WalkInReportState {
  final String referenceNumber;

  /// The dispatcher's own department (never chosen on the form). It decides
  /// which department-specific fields show.
  final EmergencyType emergencyType;

  // Reporter.
  final bool reporterDeclined;
  final String reporterName;
  final String contactNumber;

  // Incident.
  final String description;
  final String landmark;
  final String latitudeText;
  final String longitudeText;

  /// Police only: true for a non-emergency (needs a [policeConcern]).
  final bool nonEmergency;
  final PoliceConcernTypeEnum? policeConcern;

  /// Fire only.
  final FireTypeEnum? fireType;

  /// Null until the dispatcher picks one: the default then follows
  /// [nonEmergency] (see [priority]).
  final ReportPriorityEnum? priorityOverride;

  /// Extra services to alert (never the dispatcher's own).
  final Set<EmergencyType> alsoAlert;

  final bool isSubmitting;
  final String? errorMessage;

  const WalkInReportState({
    required this.referenceNumber,
    required this.emergencyType,
    this.reporterDeclined = false,
    this.reporterName = '',
    this.contactNumber = '',
    this.description = '',
    this.landmark = '',
    this.latitudeText = '',
    this.longitudeText = '',
    this.nonEmergency = false,
    this.policeConcern,
    this.fireType,
    this.priorityOverride,
    this.alsoAlert = const {},
    this.isSubmitting = false,
    this.errorMessage,
  });

  bool get isPolice => emergencyType == EmergencyType.police;
  bool get isFire => emergencyType == EmergencyType.fire;

  /// A police non-emergency. Always false for the other departments.
  bool get isPoliceNonEmergency => isPolice && nonEmergency;

  /// The priority that will be filed.
  ReportPriorityEnum get priority =>
      priorityOverride ?? walkInDefaultPriority(nonEmergency: isPoliceNonEmergency);

  /// The pin dropped on the map, or null until one is chosen. Held as text so
  /// the form keeps one representation for it.
  GeoPoint? get location {
    final lat = parseLatitude(latitudeText);
    final lng = parseLongitude(longitudeText);

    if (lat == null || lng == null) return null;

    return GeoPoint(lat, lng);
  }

  /// What still blocks "Review and Submit", in form order.
  List<String> get missing => [
        if (!reporterDeclined && walkInNameError(reporterName) != null)
          'the reporter\'s name',
        if (walkInContactError(contactNumber) != null)
          'a valid contact number (or leave it blank)',
        if (isPoliceNonEmergency && policeConcern == null)
          'the type of non-emergency',
        if (isFire && fireType == null) 'the type of fire',
        if (walkInDescriptionError(description) != null)
          'what happened (at least $walkInMinDescriptionLength characters)',
        if (location == null) 'the location on the map',
      ];

  bool get isValid => missing.isEmpty;

  /// True once anything has been entered (decides whether closing the form
  /// asks "Discard this report?").
  bool get hasContent =>
      reporterName.trim().isNotEmpty ||
      contactNumber.trim().isNotEmpty ||
      description.trim().isNotEmpty ||
      landmark.trim().isNotEmpty ||
      latitudeText.trim().isNotEmpty ||
      longitudeText.trim().isNotEmpty ||
      policeConcern != null ||
      fireType != null ||
      priorityOverride != null ||
      alsoAlert.isNotEmpty ||
      reporterDeclined ||
      nonEmergency;

  WalkInReportState copyWith({
    String? referenceNumber,
    EmergencyType? emergencyType,
    bool? reporterDeclined,
    String? reporterName,
    String? contactNumber,
    String? description,
    String? landmark,
    String? latitudeText,
    String? longitudeText,
    bool? nonEmergency,
    Object? policeConcern = _noChange,
    Object? fireType = _noChange,
    Object? priorityOverride = _noChange,
    Set<EmergencyType>? alsoAlert,
    bool? isSubmitting,
    Object? errorMessage = _noChange,
  }) {
    return WalkInReportState(
      referenceNumber: referenceNumber ?? this.referenceNumber,
      emergencyType: emergencyType ?? this.emergencyType,
      reporterDeclined: reporterDeclined ?? this.reporterDeclined,
      reporterName: reporterName ?? this.reporterName,
      contactNumber: contactNumber ?? this.contactNumber,
      description: description ?? this.description,
      landmark: landmark ?? this.landmark,
      latitudeText: latitudeText ?? this.latitudeText,
      longitudeText: longitudeText ?? this.longitudeText,
      nonEmergency: nonEmergency ?? this.nonEmergency,
      policeConcern: identical(policeConcern, _noChange)
          ? this.policeConcern
          : policeConcern as PoliceConcernTypeEnum?,
      fireType: identical(fireType, _noChange)
          ? this.fireType
          : fireType as FireTypeEnum?,
      priorityOverride: identical(priorityOverride, _noChange)
          ? this.priorityOverride
          : priorityOverride as ReportPriorityEnum?,
      alsoAlert: alsoAlert ?? this.alsoAlert,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      errorMessage: identical(errorMessage, _noChange)
          ? this.errorMessage
          : errorMessage as String?,
    );
  }
}
