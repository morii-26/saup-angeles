import 'dart:async';

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';

import '/models/responder_location_model.dart';
import 'responder_location_repository.dart';

/// Reads a responder's live position from the Firebase Realtime Database:
/// `responderLocations/{reportID}/{responderID}`. The database URL comes from
/// DefaultFirebaseOptions (firebase_options.dart).
///
/// The older layouts (`responderLocations/{reportID}` and
/// `responderLocations/{responderID}`, one position per report) are no longer
/// read: a report can now have several responders, one per service, each under
/// its own child node.
class RtdbResponderLocationRepository implements ResponderLocationRepository {
  final FirebaseDatabase _database;

  RtdbResponderLocationRepository({FirebaseDatabase? database})
      : _database = database ?? FirebaseDatabase.instance;

  static const _root = 'responderLocations';

  // Realtime Database keys can't contain . # $ [ ] or /; Firestore document
  // IDs never do, so anything else is not a usable ID.
  static final _validKey = RegExp(r'^[A-Za-z0-9_-]+$');

  @override
  Stream<ResponderLocationModel?> watchLocation(
    String reportID, {
    String responderID = '',
  }) {
    if (!_validKey.hasMatch(reportID) || !_validKey.hasMatch(responderID)) {
      return Stream.value(null);
    }

    final path = '$_root/$reportID/$responderID';

    return _database
        .ref(path)
        .onValue
        .map((event) {
          final location = ResponderLocationModel.tryFromValue(
            event.snapshot.value,
            fallbackReportID: reportID,
            fallbackResponderID: responderID,
          );

          if (location == null) return null;

          // The key already says whose node this is, but a node that is
          // labelled with a different report is not this incident's.
          if (location.reportID != reportID) return null;

          return location;
        })
        .transform(
          StreamTransformer<ResponderLocationModel?,
              ResponderLocationModel?>.fromHandlers(
            handleError: (error, stackTrace, sink) {
              // The dashboard only shows "Live tracking unavailable"; this
              // is where the actual reason (for example permission-denied)
              // shows up in the browser console.
              debugPrint('[TRACKING] Realtime Database read failed at '
                  '/$path: $error');
              sink.addError(error, stackTrace);
            },
          ),
        );
  }
}
