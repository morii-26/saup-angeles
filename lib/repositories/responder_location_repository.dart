import '/models/responder_location_model.dart';

abstract class ResponderLocationRepository {
  /// Live position of [responderID] on [reportID], read from
  /// `responderLocations/{reportID}/{responderID}`: one node per responder,
  /// because a report can have a responder from each service.
  ///
  /// Pass the responder assigned by THIS station (the response's
  /// `assignedTo`), so another service's responder is never shown. Without a
  /// [responderID] there is nothing to follow and the stream emits null.
  /// When a report is reassigned the old responder's node is removed by the
  /// server and the caller simply watches the new responder.
  ///
  /// Emits the current value immediately, then again on every change. Emits
  /// null while there is no usable position (the node is missing, was
  /// removed, or has no coordinates). Errors such as a permission problem are
  /// passed on through the stream.
  Stream<ResponderLocationModel?> watchLocation(
    String reportID, {
    String responderID = '',
  });
}
