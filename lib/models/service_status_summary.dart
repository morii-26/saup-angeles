import '/enum/emergency_type.dart';
import '/enum/report_status.dart';
import '/utils/epoch_millis.dart';
import 'response_model.dart';

/// One service's progress on an incident, as shown in the dispatcher's
/// "Service Response Statuses" section.
///
/// A dispatcher can only read their OWN station's response document (the
/// rules can't hide the other services' notes and attachments inside it), so
/// the other services come from `reports/{id}.serviceStatuses`, a notes-free
/// summary the `syncServiceStatuses` Cloud Function keeps up to date. The
/// viewer's own entry is built from their live response instead, so it never
/// waits on the function.
class ServiceStatusSummary {
  final EmergencyType serviceType;

  /// Null until the first summary is published (see [isKnown]).
  final ReportStatus? status;
  final bool isPrimary;

  /// The station (emergencyServices id) the response was routed to, '' when
  /// unrouted.
  final String serviceID;
  final bool isUnrouted;

  /// A name, or the responder's id on responses that predate stored names.
  final String assignedResponderName;
  final String assignedPartnerName;
  final DateTime? updatedAt;

  /// This is the signed-in dispatcher's own service.
  final bool isOwn;

  const ServiceStatusSummary({
    required this.serviceType,
    this.status,
    this.isPrimary = false,
    this.serviceID = '',
    this.isUnrouted = false,
    this.assignedResponderName = '',
    this.assignedPartnerName = '',
    this.updatedAt,
    this.isOwn = false,
  });

  /// A service that is on the incident but has published no status yet (the
  /// response was written before the sync function was deployed).
  const ServiceStatusSummary.unknown(
    EmergencyType type, {
    bool isPrimary = false,
  }) : this(serviceType: type, isPrimary: isPrimary);

  factory ServiceStatusSummary.fromResponse(
    ResponseModel response, {
    bool isOwn = false,
  }) {
    return ServiceStatusSummary(
      serviceType: response.serviceType,
      status: response.status,
      isPrimary: response.isPrimary,
      serviceID: response.serviceID,
      isUnrouted: response.isUnrouted,
      assignedResponderName: response.assignedResponderName.isNotEmpty
          ? response.assignedResponderName
          : response.assignedTo,
      assignedPartnerName: response.assignedPartnerName,
      isOwn: isOwn,
    );
  }

  bool get isKnown => status != null;
  bool get hasResponder => assignedResponderName.isNotEmpty;

  /// "Juan Dela Cruz & PO2 Pedro Santos", just the responder when there is no
  /// partner, '' when nobody is assigned.
  String get assignedUnitLabel {
    if (assignedResponderName.isEmpty) return '';
    if (assignedPartnerName.isEmpty) return assignedResponderName;

    return '$assignedResponderName & $assignedPartnerName';
  }

  static String _string(Object? raw) => raw is String ? raw.trim() : '';

  /// Reads one entry of the report's `serviceStatuses` map. [key] is the map
  /// key (the service type), used when the entry has no `serviceType`.
  /// Null when the service type can't be told.
  static ServiceStatusSummary? tryFromMap(String key, Object? raw) {
    if (raw is! Map) return null;

    final type = tryParseEmergencyType(_string(raw['serviceType'])) ??
        tryParseEmergencyType(key);

    if (type == null) return null;

    final ms = parseEpochMillis(raw['updatedAt']);

    return ServiceStatusSummary(
      serviceType: type,
      status: parseReportStatus(_string(raw['status'])),
      isPrimary: raw['isPrimary'] == true,
      serviceID: _string(raw['serviceID']),
      isUnrouted: _string(raw['routingStatus']) == 'unrouted',
      assignedResponderName: _string(raw['assignedResponderName']),
      assignedPartnerName: _string(raw['assignedPartnerName']),
      updatedAt: ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms),
    );
  }

  /// Reads a report's whole `serviceStatuses` field (null / missing = none).
  static List<ServiceStatusSummary> parseAll(Object? raw) {
    if (raw is! Map) return const [];

    return [
      for (final entry in raw.entries)
        if (tryFromMap(entry.key.toString(), entry.value) case final s?) s,
    ];
  }

  /// The list the dialog shows: one entry per STATION on the incident, grouped
  /// by service (primary service first, then the secondary ones in order; the
  /// primary station before any further station of the same service):
  ///
  ///  * [published] are the summaries from the report document;
  ///  * [own] (the dispatcher's live response) replaces the published entry
  ///    of its own station, so a change shows at once;
  ///  * a service with no entry yet becomes [ServiceStatusSummary.unknown].
  static List<ServiceStatusSummary> merge({
    required EmergencyType primary,
    required List<EmergencyType> secondary,
    required List<ServiceStatusSummary> published,
    ResponseModel? own,
  }) {
    final entries = <ServiceStatusSummary>[...published];

    if (own != null) {
      final live = ServiceStatusSummary.fromResponse(own, isOwn: true);

      // Same station first; failing that, a published entry of the same
      // service that never recorded a station (older responses).
      var at = entries.indexWhere(
        (s) => s.serviceType == own.serviceType && s.serviceID == own.serviceID,
      );

      if (at < 0) {
        at = entries.indexWhere(
          (s) => s.serviceType == own.serviceType && s.serviceID.isEmpty,
        );
      }

      if (at >= 0) {
        entries[at] = live;
      } else {
        entries.add(live);
      }
    }

    final order = <EmergencyType>[primary];

    for (final type in [...secondary, ...entries.map((s) => s.serviceType)]) {
      if (!order.contains(type)) order.add(type);
    }

    return [
      for (final type in order) ..._entriesOf(type, entries, primary),
    ];
  }

  /// The entries of one service: the primary station's first, then the rest;
  /// [ServiceStatusSummary.unknown] when the service has none yet.
  static List<ServiceStatusSummary> _entriesOf(
    EmergencyType type,
    List<ServiceStatusSummary> entries,
    EmergencyType primary,
  ) {
    final ofType = entries.where((s) => s.serviceType == type).toList();

    if (ofType.isEmpty) {
      return [ServiceStatusSummary.unknown(type, isPrimary: type == primary)];
    }

    return [
      ...ofType.where((s) => s.isPrimary),
      ...ofType.where((s) => !s.isPrimary),
    ];
  }
}
