import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/reporter_account.dart';
import '/models/reporter_snapshot.dart';
import '/viewmodels/reports_viewmodel.dart' show reporterRepositoryProvider;

/// The reporter's account (verification status and profile picture), live,
/// keyed by userID. null = no `users` account (a guest / SMS reporter).
///
/// Both dashboards' report dialogs read this one provider, so the badge and
/// the avatar are identical for a Dispatcher and a Super Admin, and they
/// update by themselves if the account changes while a dialog is open. One
/// document per open dialog, instead of the whole `users` collection.
final reporterAccountProvider = StreamProvider.autoDispose
    .family<ReporterAccount?, String>((ref, userId) {
  return ref.watch(reporterRepositoryProvider).watchReporterAccount(userId);
});

/// The profile copy locked when the account was approved, with its frozen
/// profile picture, keyed by userID. null = never approved / no copy.
final approvedSnapshotProvider = StreamProvider.autoDispose
    .family<ReporterSnapshot?, String>((ref, userId) {
  return ref.watch(reporterRepositoryProvider).watchApprovedSnapshot(userId);
});

/// The https URL of a reporter's profile picture, from whatever the account
/// stores. A normal download URL is used as is; a `gs://` link or a Storage
/// path is turned into a download URL through Firebase Storage. null when
/// there is no picture or it cannot be fetched (the avatar then shows the
/// plain person icon).
final reporterPhotoUrlProvider =
    FutureProvider.autoDispose.family<String?, String>((ref, raw) async {
  final value = raw.trim();

  if (value.isEmpty) return null;

  if (value.startsWith('http://') || value.startsWith('https://')) {
    return value;
  }

  try {
    final storage = FirebaseStorage.instance;
    final reference = value.startsWith('gs://')
        ? storage.refFromURL(value)
        : storage.ref(value);

    return await reference.getDownloadURL();
  } catch (e) {
    debugPrint('[REPORTER PHOTO] could not load $value: $e');

    return null;
  }
});
