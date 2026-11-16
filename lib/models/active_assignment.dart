import '/enum/report_status.dart';

/// A responder currently assigned to one of this station's open responses
/// (`responses/{reportID}_{serviceType}` that is accepted or en route). These
/// are the responders a dispatcher may MOVE to a different report without
/// first un-dispatching them (see dispatchResponder's `fromReportId`).
///
/// Read from the response document, so it only ever lists the primary
/// responder of an assignment, never a vehicle-crew member or a partner
/// (they travel with the primary).
class ActiveAssignment {
  final String reportId;
  final String responderId;
  final String responderName;

  /// accepted or dispatched (en route). On scene and resolved are not
  /// reassignable, so they are never listed.
  final ReportStatus status;

  /// Police buddy-system partner paired on this assignment ('' = none). The
  /// partner moves with the primary.
  final String partnerId;
  final String partnerName;

  /// Vehicle the primary was sent on, and how many crew members ride with
  /// them (they move too).
  final String vehicleName;
  final int crewCount;

  const ActiveAssignment({
    required this.reportId,
    required this.responderId,
    required this.status,
    this.responderName = '',
    this.partnerId = '',
    this.partnerName = '',
    this.vehicleName = '',
    this.crewCount = 0,
  });
}
