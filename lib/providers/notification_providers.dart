import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/notification_alert_model.dart';
import '/repositories/firestore_notification_history_repository.dart';
import '/repositories/firestore_notification_repository.dart';
import '/repositories/notification_history_repository.dart';
import '/repositories/notification_repository.dart';
import '/providers/auth_provider.dart';
import '/services/audio/new_report_sound.dart';
import '/services/audio/report_update_sound.dart';
import '/utils/report_origin.dart';

final notificationRepositoryProvider = Provider<NotificationRepository>((ref) {
  return FirestoreNotificationRepository();
});

final notificationHistoryRepositoryProvider =
    Provider<NotificationHistoryRepository>((ref) {
  return FirestoreNotificationHistoryRepository();
});

/// Emits one item per thing that happens on the signed-in dispatcher's
/// station's responses: a lifecycle change (new / dispatched / onScene /
/// resolved / cancelled), a responder note or attachment, or a silent report-update
/// signal that only rings the chime.
/// Re-subscribes automatically if the dispatcher (and therefore their
/// station) changes.
final reportEventsProvider = StreamProvider.autoDispose<StationActivity>((ref) {
  final department = ref.watch(currentDispatcherProvider.select((d) => d?.department));
  final serviceID = ref.watch(currentDispatcherProvider.select((d) => d?.assignedAgencyID));
  if (department == null || serviceID == null) {
    return const Stream<StationActivity>.empty();
  }

  final repository = ref.watch(notificationRepositoryProvider);
  return repository.watchStationActivity(department, serviceID);
});

/// The signed-in dispatcher's persisted notification log (newest first),
/// straight from Firestore. Emits an empty list when nobody is signed in so
/// the previous dispatcher's log never lingers after logout.
final notificationHistoryProvider =
    StreamProvider.autoDispose<List<NotificationAlertModel>>((ref) {
  final dispatcherId = ref.watch(currentDispatcherProvider.select((d) => d?.uid));
  if (dispatcherId == null) {
    return Stream.value(const <NotificationAlertModel>[]);
  }

  final repository = ref.watch(notificationHistoryRepositoryProvider);
  return repository.watchHistory(dispatcherId);
});

class NotificationCenterState {
  final List<NotificationAlertModel> history;
  final List<NotificationAlertModel> activeOverlays;
  final int unreadCount;

  const NotificationCenterState({
    this.history = const [],
    this.activeOverlays = const [],
    this.unreadCount = 0,
  });

  NotificationCenterState copyWith({
    List<NotificationAlertModel>? history,
    List<NotificationAlertModel>? activeOverlays,
    int? unreadCount,
  }) {
    return NotificationCenterState(
      history: history ?? this.history,
      activeOverlays: activeOverlays ?? this.activeOverlays,
      unreadCount: unreadCount ?? this.unreadCount,
    );
  }
}

class NotificationCenterNotifier extends Notifier<NotificationCenterState> {
  @override
  NotificationCenterState build() {
    // The persisted log is the source of truth for [history] and
    // [unreadCount]. Because it lives in Firestore, it survives logout, app
    // restarts, and switching browsers.
    ref.listen<AsyncValue<List<NotificationAlertModel>>>(
      notificationHistoryProvider,
      (previous, next) {
        next.whenData((history) {
          state = state.copyWith(
            history: history,
            unreadCount: history.where((a) => !a.isRead).length,
          );
        });
      },
    );

    // React to every report lifecycle event for this dispatcher's
    // department. This keeps listening for the lifetime of the app session,
    // independent of whichever dashboard tab is currently on screen.
    ref.listen<AsyncValue<StationActivity>>(reportEventsProvider, (previous, next) {
      next.whenData(_onActivity);
    });

    // Floating banners are session-only: drop them when the dispatcher
    // changes (logout / login) so stale banners never carry over.
    ref.listen<String?>(
      currentDispatcherProvider.select((d) => d?.uid),
      (previous, next) {
        if (previous != next && state.activeOverlays.isNotEmpty) {
          state = state.copyWith(activeOverlays: const []);
        }
      },
    );

    return const NotificationCenterState();
  }

  Future<void> _onActivity(StationActivity activity) async {
    switch (activity) {
      case ReportUpdateActivity():
        // An ongoing report changed and there is no notification for it:
        // just the chime. The repository already left out the initial load,
        // the dispatcher's own writes, no-op rewrites and resolved reports.
        if (ref.read(currentDispatcherProvider) == null) return;
        ref.read(reportUpdateSoundProvider).play();
      case ReportNotificationEvent():
        await _onEvent(activity);
    }
  }

  Future<void> _onEvent(ReportNotificationEvent event) async {
    final dispatcherId = ref.read(currentDispatcherProvider)?.uid;
    if (dispatcherId == null) return;

    final alert = NotificationAlertModel.fromEvent(
      type: event.type,
      report: event.report,
      detail: event.detail,
      itemCount: event.itemCount,
      idKey: event.idKey,
      occurredAt: event.occurredAt,
    );

    var isNew = true;
    try {
      // Deterministic IDs make this idempotent: a replayed event (for
      // example after logging back in) finds the existing entry, so it adds
      // no duplicate to the log and shows no repeat banner.
      isNew = await ref
          .read(notificationHistoryRepositoryProvider)
          .addIfAbsent(dispatcherId, alert);
    } catch (e) {
      // Emergency context: if the write fails (offline, permissions), still
      // show the banner rather than leaving the dispatcher blind. It just
      // won't appear in the persisted log.
      debugPrint('Failed to persist notification ${alert.id}: $e');
    }

    if (!isNew) return;
    // Logged out or switched account while the write was in flight.
    if (ref.read(currentDispatcherProvider)?.uid != dispatcherId) return;

    state = state.copyWith(
      activeOverlays: [...state.activeOverlays, alert],
    );

    // This point is reached once per notification (the persisted log drops
    // replays), so each sound below rings once per real event.
    switch (alert.type) {
      case NotificationEventType.newReport:
        // The alarm is for a brand-new report only. SMS reports are ingested
        // by the dispatcher themselves, so they stay silent (so do walk-in
        // reports).
        if (!isDispatcherFiledOrigin(
          source: event.report.source,
          type: event.report.reportType,
        )) {
          ref.read(newReportSoundProvider).play();
        }
      case NotificationEventType.cancelled:
        // The reporter (or a colleague) cancelled: the same chime as any other
        // update to a report. Reached once per cancellation, because the
        // deterministic ID drops replays above. The dispatcher's own
        // confirmation of a cancel request is logged but stays silent.
        if (!event.fromLocalWrite) {
          ref.read(reportUpdateSoundProvider).play();
        }
      case NotificationEventType.responderNote:
      case NotificationEventType.responderAttachment:
        // A responder's note or file: the same chime as any other update to
        // an ongoing report. (The repository only raises these while the
        // response is not resolved.)
        ref.read(reportUpdateSoundProvider).play();
      case NotificationEventType.dispatched:
      case NotificationEventType.onScene:
      case NotificationEventType.resolved:
        // The matching report-update chime (dispatched / on scene) comes
        // from the ReportUpdateActivity for the same change; resolved is
        // silent by design.
        break;
    }
  }

  /// Removes a banner from the floating overlay stack. Called by the banner
  /// itself once its auto-dismiss timer (or an early close tap) fires. The
  /// alert stays in [NotificationCenterState.history] — this only affects
  /// what's currently floating on screen.
  void dismissOverlay(String alertId) {
    state = state.copyWith(
      activeOverlays: state.activeOverlays.where((a) => a.id != alertId).toList(),
    );
  }

  /// Permanently removes one notification: it disappears from the UI
  /// immediately, then the Firestore document is deleted. If the delete
  /// fails, the entry is put back and `false` is returned.
  Future<bool> removeNotification(String alertId) async {
    final dispatcherId = ref.read(currentDispatcherProvider)?.uid;
    if (dispatcherId == null) return false;

    final index = state.history.indexWhere((a) => a.id == alertId);
    final removed = index == -1 ? null : state.history[index];

    // Optimistic: drop it from the log, the unread badge, and any banner
    // still floating on screen.
    final remaining = state.history.where((a) => a.id != alertId).toList();
    state = state.copyWith(
      history: remaining,
      activeOverlays:
          state.activeOverlays.where((a) => a.id != alertId).toList(),
      unreadCount: remaining.where((a) => !a.isRead).length,
    );

    try {
      await ref
          .read(notificationHistoryRepositoryProvider)
          .deleteNotification(dispatcherId, alertId);
      return true;
    } catch (e) {
      debugPrint('Failed to delete notification $alertId: $e');

      // Roll back — but only if the same dispatcher is still signed in and
      // the history stream hasn't already restored it.
      final stillSignedIn =
          ref.read(currentDispatcherProvider)?.uid == dispatcherId;
      if (removed != null &&
          stillSignedIn &&
          !state.history.any((a) => a.id == alertId)) {
        final restored = [...state.history, removed]
          ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
        state = state.copyWith(
          history: restored,
          unreadCount: restored.where((a) => !a.isRead).length,
        );
      }
      return false;
    }
  }

  /// Marks ONE notification as read: the bell calls this when the dispatcher
  /// clicks it to open its report. Optimistic (the dot and the badge update
  /// at once), then written to Firestore; if the write fails the entry goes
  /// back to unread.
  Future<void> markRead(String alertId) async {
    final dispatcherId = ref.read(currentDispatcherProvider)?.uid;
    if (dispatcherId == null) return;

    final index = state.history.indexWhere((a) => a.id == alertId);
    if (index == -1 || state.history[index].isRead) return;

    final updated = [...state.history];
    updated[index] = updated[index].copyWith(isRead: true);
    state = state.copyWith(
      history: updated,
      unreadCount: updated.where((a) => !a.isRead).length,
    );

    try {
      await ref
          .read(notificationHistoryRepositoryProvider)
          .markRead(dispatcherId, alertId);
    } catch (e) {
      debugPrint('Failed to mark notification $alertId read: $e');

      final stillSignedIn =
          ref.read(currentDispatcherProvider)?.uid == dispatcherId;
      final at = state.history.indexWhere((a) => a.id == alertId);
      if (stillSignedIn && at != -1) {
        final reverted = [...state.history];
        reverted[at] = reverted[at].copyWith(isRead: false);
        state = state.copyWith(
          history: reverted,
          unreadCount: reverted.where((a) => !a.isRead).length,
        );
      }
    }
  }

  /// Marks every logged notification as read in Firestore; the history
  /// stream then updates [state] (including the unread badge).
  /// Call this ONLY when the dispatcher explicitly asks for it ("Mark all as
  /// read" in the bell) — never on a timer, on opening the bell, or on
  /// overlay dismiss.
  Future<void> clearUnread() async {
    if (state.unreadCount == 0) return;
    final dispatcherId = ref.read(currentDispatcherProvider)?.uid;
    if (dispatcherId == null) return;

    try {
      await ref
          .read(notificationHistoryRepositoryProvider)
          .markAllRead(dispatcherId);
    } catch (e) {
      debugPrint('Failed to mark notifications read: $e');
    }
  }
}

final notificationCenterProvider =
    NotifierProvider<NotificationCenterNotifier, NotificationCenterState>(
  NotificationCenterNotifier.new,
);