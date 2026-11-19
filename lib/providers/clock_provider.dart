import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/audit/audit_action.dart';
import '/models/audit/audit_constants.dart';
import '/providers/audit_provider.dart';
import '/providers/auth_provider.dart';
import '/repositories/firestore_clock_repository.dart';
import '/services/clock/app_clock.dart';
import '/services/clock/network_time.dart';

enum ClockSyncStatus { idle, syncing, synced, failed }

@immutable
class ClockState {
  const ClockState({
    required this.settings,
    this.syncStatus = ClockSyncStatus.idle,
    this.lastSyncedAt,
    this.networkOffsetMs = 0,
    this.revision = 0,
  });

  final ClockSettings settings;
  final ClockSyncStatus syncStatus;

  /// Real time of the last successful sync with the server.
  final DateTime? lastSyncedAt;

  /// Network time minus device time. Shown so the person can see how far off
  /// the device clock is.
  final int networkOffsetMs;

  /// Goes up whenever the app's "now" visibly changes (the person picked
  /// another clock, or a sync moved it by 30 s or more). Screens that compute
  /// from the clock watch this so they refresh straight away.
  final int revision;

  ClockState copyWith({
    ClockSettings? settings,
    ClockSyncStatus? syncStatus,
    DateTime? lastSyncedAt,
    int? networkOffsetMs,
    int? revision,
  }) =>
      ClockState(
        settings: settings ?? this.settings,
        syncStatus: syncStatus ?? this.syncStatus,
        lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
        networkOffsetMs: networkOffsetMs ?? this.networkOffsetMs,
        revision: revision ?? this.revision,
      );
}

final clockRepositoryProvider = Provider<FirestoreClockRepository>(
  (ref) => FirestoreClockRepository(),
);

/// Owns the app clock's state. The clock itself is [AppClock] (a plain static,
/// so models and repositories can read it without a `ref`). This controller
/// follows the shared setting in Firestore (`system/appClock`), keeps the
/// network offset fresh, and tells the UI when the time changed.
class ClockController extends Notifier<ClockState> {
  static const _resyncEvery = Duration(minutes: 5);

  @override
  ClockState build() {
    // Network time until the shared setting arrives (and again after sign-out,
    // since this rebuilds whenever the signed-in person changes).
    AppClock.instance.applySettings(const ClockSettings());

    final timer = Timer.periodic(_resyncEvery, (_) => syncNow());
    ref.onDispose(timer.cancel);

    // The setting can only be read once signed in (see firestore.rules). If
    // it can't be read, the app simply stays on network time.
    final user = ref.watch(authStateChangesProvider).value;

    if (user != null) {
      final sub = ref.read(clockRepositoryProvider).watch().listen(
            _onSharedSettings,
            onError: (_) => _onSharedSettings(const ClockSettings()),
          );

      ref.onDispose(sub.cancel);
    }

    // First sync right after startup (state can't be changed inside build).
    Future<void>.microtask(syncNow);

    return const ClockState(settings: ClockSettings());
  }

  void _onSharedSettings(ClockSettings shared) {
    if (!ref.mounted || shared == state.settings) return;

    AppClock.instance.applySettings(shared);

    state = state.copyWith(settings: shared, revision: state.revision + 1);
  }

  /// Asks the server for the time and updates the network offset.
  Future<void> syncNow() async {
    state = state.copyWith(syncStatus: ClockSyncStatus.syncing);

    final offset = await fetchNetworkOffsetMs();

    if (!ref.mounted) return;

    if (offset == null) {
      state = state.copyWith(syncStatus: ClockSyncStatus.failed);
      return;
    }

    final clock = AppClock.instance;
    final moved = offset - clock.networkOffsetMs;

    clock.applyNetworkOffset(offset);

    state = state.copyWith(
      syncStatus: ClockSyncStatus.synced,
      lastSyncedAt: clock.real,
      networkOffsetMs: offset,
      revision: moved.abs() >= 30000 ? state.revision + 1 : state.revision,
    );
  }

  /// Back to real network time, for everyone. Dispatchers and Super Admins
  /// (the rules refuse anyone else).
  Future<void> useNetworkTime() => _save(const ClockSettings());

  /// Uses [when] as "now" for everyone. With [keepRunning] the clock keeps
  /// ticking from there; otherwise it stays stopped at [when]. Dispatchers
  /// and Super Admins.
  Future<void> setCustomTime(DateTime when, {required bool keepRunning}) {
    final ms = when.millisecondsSinceEpoch;

    return _save(
      ClockSettings(
        mode: ClockMode.custom,
        customOffsetMs: ms - AppClock.realNow().millisecondsSinceEpoch,
        frozenAtMs: keepRunning ? null : ms,
      ),
      customTime: when,
    );
  }

  /// Resolves once the server has accepted the change. The new time shows up
  /// here through [_onSharedSettings], like on every other device.
  Future<void> _save(ClockSettings settings, {DateTime? customTime}) async {
    final uid = ref.read(authStateChangesProvider).value?.uid;

    if (uid == null) throw StateError('Not signed in.');

    final previousMode = state.settings.mode.name;

    await ref.read(clockRepositoryProvider).save(settings, updatedBy: uid);

    _audit(settings, previousMode: previousMode, customTime: customTime);
  }

  /// One audit entry per change: the clock is shared, so who moved it matters.
  /// Never blocks or fails the change itself.
  void _audit(
    ClockSettings settings, {
    required String previousMode,
    DateTime? customTime,
  }) {
    final auth = ref.read(authProvider);
    final dispatcher = auth.user;
    final isDispatcher = dispatcher != null;

    unawaited(
      ref.read(auditLoggerProvider).log(
            action: AuditAction.clockChanged,
            actorType: isDispatcher
                ? AuditActorType.dispatcher
                : AuditActorType.superAdmin,
            actorName: isDispatcher ? dispatcher.fullName : auth.admin?.fullName,
            targetId: 'appClock',
            targetType: AuditTargetType.system,
            metadata: {
              'mode': settings.mode.name,
              'previousMode': previousMode,
              if (customTime != null)
                'customTime': customTime.toUtc().toIso8601String(),
              if (settings.isCustom) 'keepRunning': !settings.isFrozen,
            },
          ),
    );
  }
}

final clockProvider = NotifierProvider<ClockController, ClockState>(
  ClockController.new,
);

/// Just the revision number. Watch this from anything that computes from
/// [AppClock.now] so it refreshes when the person changes the clock.
final clockRevisionProvider = Provider<int>(
  (ref) => ref.watch(clockProvider.select((s) => s.revision)),
);
