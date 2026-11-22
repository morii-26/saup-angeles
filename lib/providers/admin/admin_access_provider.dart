import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/admin/admin_access.dart';
import '/models/admin/admin_model.dart';
import '/providers/admin/super_admin_security_provider.dart';
import '/providers/auth_provider.dart';

/// What the signed-in Super Admin account may open and do (see
/// [AdminAccess]).
///
/// Starts from the account loaded at sign-in and then follows the live
/// `superAdmins/{uid}` document, so when the primary Super Admin changes a
/// sub-role account's privileges its open dashboard updates straight away.
/// Because the data is also protected by firestore.rules (which read the same
/// document), a stale screen could never show more than the rules allow.
final adminAccessProvider = Provider<AdminAccess>((ref) {
  final admin = ref.watch(authProvider.select((s) => s.admin));

  if (admin == null) return AdminAccess.none;

  final live = ref.watch(superAdminSecurityProvider).value;
  final role = live?.role ?? admin.role;

  if (role == kSuperAdminRole) return const AdminAccess(isPrimary: true);

  // A sub-role account has only what the document lists. Anything else,
  // including a role this app does not know, has nothing beyond Dashboard
  // and Profile.
  return AdminAccess(
    isPrimary: false,
    privileges: role == kSuperAdminSubRole
        ? (live != null ? live.privileges : admin.privileges)
        : const {},
  );
});
