import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/admin/citizen_user_model.dart';
import '/models/audit/audit_action.dart';
import '/models/audit/audit_constants.dart';
import '/providers/admin/guardian_consent_provider.dart';
import '/providers/audit_provider.dart';
import '/providers/auth_provider.dart';
import '/state/admin/guardian_consent_state.dart';

class GuardianConsentViewModel extends Notifier<GuardianConsentState> {
  @override
  GuardianConsentState build() => const GuardianConsentState();

  void setFilter(ConsentFilter filter) {
    state = state.copyWith(filter: filter);
  }

  void setQuery(String query) {
    state = state.copyWith(query: query);
  }

  /// Resets the minor's send counter to 0 and records it in the audit log.
  /// Returns an error message, or null on success. The live users stream
  /// updates the row (the Reset button disappears) by itself.
  Future<String?> resetSendLimit(CitizenUser user) async {
    final admin = ref.read(authProvider).admin;

    if (admin == null) return 'Only a Super Admin can reset the send limit.';
    if (state.updating.contains(user.uid)) return null;

    state = state.copyWith(updating: {...state.updating, user.uid});

    try {
      await ref.read(guardianConsentRepositoryProvider).resetSendLimit(user.uid);

      // Only a successful reset is audited. Logging never throws or blocks.
      unawaited(
        ref.read(auditLoggerProvider).log(
          action: AuditAction.userConsentLimitReset,
          actorType: AuditActorType.superAdmin,
          actorName: admin.fullName,
          targetId: user.uid,
          targetType: AuditTargetType.user,
          metadata: {'previousSendCount': user.consentSendCount},
        ),
      );

      return null;
    } on FirebaseException catch (e) {
      return e.code == 'permission-denied'
          ? 'Could not reset: the send limit is no longer reached, or you '
              'do not have permission.'
          : 'Could not reset the send limit. Please try again.';
    } catch (_) {
      return 'Could not reset the send limit. Please try again.';
    } finally {
      if (ref.mounted) {
        state = state.copyWith(updating: {...state.updating}..remove(user.uid));
      }
    }
  }
}
