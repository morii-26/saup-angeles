import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/session/active_session.dart';
import '/providers/auth_provider.dart';
import '/repositories/firestore_session_repository.dart';
import '/repositories/session_repository.dart';
import '/state/session_guard_state.dart';
import '/viewmodels/session_guard_viewmodel.dart';

final sessionRepositoryProvider = Provider<SessionRepository>((ref) {
  return FirestoreSessionRepository();
});

/// Live `sessions/{uid}`. autoDispose: the listener lives only while
/// someone is signed in and [sessionEnforcerProvider] is watching it.
final activeSessionProvider =
    StreamProvider.autoDispose.family<ActiveSession?, String>((ref, uid) {
  return ref.watch(sessionRepositoryProvider).watch(uid);
});

final sessionGuardProvider =
    NotifierProvider<SessionGuardViewModel, SessionGuardState>(
  SessionGuardViewModel.new,
);

/// A message to show on the sign-in page, set just before the app signs
/// someone out by itself and cleared once shown.
class SessionNoticeNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void show(String message) => state = message;

  void clear() => state = null;
}

final sessionNoticeProvider =
    NotifierProvider<SessionNoticeNotifier, String?>(
  SessionNoticeNotifier.new,
);

/// The persistent listener: while a user is signed in, every server snapshot
/// of their `sessions` document is handed to the session guard.
///
/// Kept running by a listener on the app's root container (see main.dart),
/// so it is never paused by a dialog or page covering the screen.
final sessionEnforcerProvider = Provider<void>((ref) {
  final uid = ref.watch(authStateChangesProvider.select((a) => a.value?.uid));

  if (uid == null) return;

  ref.listen<AsyncValue<ActiveSession?>>(activeSessionProvider(uid), (
    _,
    next,
  ) {
    final remote = next.value;

    // A cached snapshot can be stale; wait for the server's.
    if (remote == null || remote.isFromCache) return;

    ref.read(sessionGuardProvider.notifier).onRemoteSession(remote);
  });
});
