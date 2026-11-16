import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/admin/dispatcher_account_model.dart';
import '/repositories/admin/dispatcher_admin_repository.dart';
import '/repositories/admin/firestore_dispatcher_admin_repository.dart';
import '/state/admin/dispatcher_admin_state.dart';
import '/viewmodels/admin/dispatcher_admin_viewmodel.dart';

final dispatcherAdminRepositoryProvider =
    Provider<DispatcherAdminRepository>((ref) {
  return FirestoreDispatcherAdminRepository();
});

final dispatcherAdminProvider =
    NotifierProvider<DispatcherAdminViewModel, DispatcherAdminState>(
  DispatcherAdminViewModel.new,
);

/// Live list of all dispatchers across departments.
final dispatcherAccountsProvider =
    StreamProvider<List<DispatcherAccount>>((ref) {
  return ref.watch(dispatcherAdminRepositoryProvider).watchDispatchers();
});
