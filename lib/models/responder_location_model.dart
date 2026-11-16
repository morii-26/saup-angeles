import '/services/clock/app_clock.dart';
/// A responder's live position for one report, as written to the Realtime
/// Database node `responderLocations/{reportID}/{responderID}` by the
/// responder's mobile app (one node per responder).
class ResponderLocationModel {
  final String reportID;
  final String responderID;
  final String userID;
  final double latitude;
  final double longitude;

  /// When the responder's device last wrote the position. The app writes an
  /// ISO-8601 string without a time zone (device local time), which is read
  /// as local time here. Null when missing or unreadable.
  final DateTime? updatedAt;

  const ResponderLocationModel({
    required this.reportID,
    required this.responderID,
    required this.userID,
    required this.latitude,
    required this.longitude,
    required this.updatedAt,
  });

  /// Builds a location from a raw Realtime Database snapshot value.
  ///
  /// Returns null when [value] is not a map (the node does not exist yet or
  /// was removed) or when it has no usable coordinates, so a half-written or
  /// malformed node never puts a pin at 0,0. [fallbackReportID] and
  /// [fallbackResponderID] (the node's path keys) are used when the stored
  /// `reportID` / `responderID` are missing.
  static ResponderLocationModel? tryFromValue(
    Object? value, {
    required String fallbackReportID,
    String fallbackResponderID = '',
  }) {
    if (value is! Map) return null;

    final lat = _toDouble(value['latitude']);
    final lng = _toDouble(value['longitude']);

    if (lat == null || lng == null) return null;
    if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return null;

    String text(Object? v) => v is String ? v : '';

    final storedReportID = text(value['reportID']);

    return ResponderLocationModel(
      reportID: storedReportID.isEmpty ? fallbackReportID : storedReportID,
      responderID: text(value['responderID']).isEmpty
          ? fallbackResponderID
          : text(value['responderID']),
      userID: text(value['userID']),
      latitude: lat,
      longitude: lng,
      updatedAt: _toDateTime(value['updatedAt']),
    );
  }

  /// Time since the last update, or null when [updatedAt] is unknown.
  Duration? age([DateTime? now]) {
    final at = updatedAt;

    if (at == null) return null;

    return (now ?? AppClock.realNow()).difference(at);
  }

  static double? _toDouble(Object? v) {
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v);
    return null;
  }

  static DateTime? _toDateTime(Object? v) {
    if (v is String) return DateTime.tryParse(v);
    if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
    return null;
  }
}
