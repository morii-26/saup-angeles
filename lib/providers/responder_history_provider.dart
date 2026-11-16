import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/dispatched_report_entry.dart';
import '/repositories/firestore_responder_history_repository.dart';
import '/repositories/responder_history_repository.dart';
import 'auth_provider.dart';

/// Null while no dispatcher is signed in. Scoped to the dispatcher's station,
/// which firestore.rules require for reading `responses`.
final responderHistoryRepositoryProvider =
    Provider<ResponderHistoryRepository?>((ref) {
  final dispatcher = ref.watch(currentDispatcherProvider);

  if (dispatcher == null) return null;

  return FirestoreResponderHistoryRepository(serviceID: dispatcher.serviceID);
});

/// Which responder's history to load. A record, so two lookups for the same
/// responder share one provider instance (records compare by value).
typedef ResponderHistoryKey = ({String responderId, bool isPartner});

/// Every incident the responder was dispatched to, newest first.
///
/// autoDispose: nothing is read until the dispatcher opens "View Dispatched
/// Reports", and the result is dropped when the dialog closes. The date
/// filter is applied on this list by the widget, so it never re-reads.
final dispatchedReportsProvider = FutureProvider.autoDispose
    .family<List<DispatchedReportEntry>, ResponderHistoryKey>((ref, key) async {
  final repository = ref.watch(responderHistoryRepositoryProvider);

  if (repository == null) return const [];

  return repository.fetchDispatchedReports(
    responderId: key.responderId,
    isPartner: key.isPartner,
  );
});
