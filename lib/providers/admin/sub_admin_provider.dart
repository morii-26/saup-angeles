import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/admin/sub_admin_account_model.dart';
import '/repositories/admin/firestore_sub_admin_repository.dart';
import '/repositories/admin/sub_admin_repository.dart';
import '/state/admin/sub_admin_state.dart';
import '/viewmodels/admin/sub_admin_viewmodel.dart';

final subAdminRepositoryProvider = Provider<SubAdminRepository>((ref) {
  return FirestoreSubAdminRepository();
});

final subAdminProvider = NotifierProvider<SubAdminViewModel, SubAdminState>(
  SubAdminViewModel.new,
);

/// Live list of every sub-role account (primary Super Admin only).
final subAdminAccountsProvider =
    StreamProvider<List<SubAdminAccount>>((ref) {
  return ref.watch(subAdminRepositoryProvider).watchSubAdmins();
});
