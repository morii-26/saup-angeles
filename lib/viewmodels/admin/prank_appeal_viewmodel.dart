import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/admin/citizen_user_model.dart';
import '/models/audit/audit_action.dart';
import '/models/audit/audit_constants.dart';
import '/providers/admin/prank_appeal_provider.dart';
import '/providers/audit_provider.dart';
import '/providers/auth_provider.dart';
import '/state/admin/prank_appeal_state.dart';

class PrankAppealViewModel extends Notifier<PrankAppealState> {
  @override
  PrankAppealState build() => const PrankAppealState();

  void setQuery(String query) {
    state = state.copyWith(query: query);
  }

  /// Lifts the prank lock and records it in the audit log. Returns an error
  /// message, or null on success. The live users stream removes the row by
  /// itself.
  Future<String?> liftLock(CitizenUser user) async {
    final admin = ref.read(authProvider).admin;

    if (admin == null) return 'Only a Super Admin can lift a prank lock.';
    if (state.updating.contains(user.uid)) return null;

    state = state.copyWith(updating: {...state.updating, user.uid});

    try {
      await ref.read(prankAppealRepositoryProvider).liftLock(user.uid);

      // Only a successful lift is audited. Logging never throws or blocks.
      unawaited(
        ref.read(auditLoggerProvider).log(
          action: AuditAction.userPrankLockLifted,
          actorType: AuditActorType.superAdmin,
          actorName: admin.fullName,
          targetId: user.uid,
          targetType: AuditTargetType.user,
          metadata: {'previousStrikeCount': user.prankStrikes},
        ),
      );

      return null;
    } on FirebaseException catch (e) {
      return e.code == 'permission-denied'
          ? 'Could not lift the lock: this account is no longer locked for '
              'prank reports, or you do not have permission.'
          : 'Could not lift the lock. Please try again.';
    } catch (_) {
      return 'Could not lift the lock. Please try again.';
    } finally {
      if (ref.mounted) {
        state = state.copyWith(updating: {...state.updating}..remove(user.uid));
      }
    }
  }
}
