import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/prank_restriction.dart';
import '/services/clock/app_clock.dart';
import '/viewmodels/reports_viewmodel.dart' show reporterRepositoryProvider;

/// Every account whose reporting is banned, suspended or locked for pranks,
/// kept live from Firestore. (May still hold suspensions that have ended;
/// [restrictedReporterIdsProvider] applies the clock.)
final prankRestrictionsProvider = StreamProvider<List<PrankRestriction>>((ref) {
  return ref.watch(reporterRepositoryProvider).watchPrankRestrictions();
});

/// The user IDs whose reports are held out of Live Incidents and Reports right
/// now. It recomputes by itself when a suspension ends (nothing changes in
/// Firestore at that moment), and when a Super Admin lifts a lock. If the
/// stream fails nothing is held, so a Firestore problem can never hide
/// incidents from dispatch.
final restrictedReporterIdsProvider = Provider<Set<String>>((ref) {
  final restrictions =
      ref.watch(prankRestrictionsProvider).value ?? const <PrankRestriction>[];

  final now = AppClock.realNow();
  final nextEnd = nextRestrictionEnd(restrictions, now);

  if (nextEnd != null) {
    // Browsers fire a timer longer than ~24 days immediately, so wake up at
    // least hourly; each wake-up just recomputes and reschedules.
    var wait = nextEnd.difference(now) + const Duration(seconds: 1);
    if (wait > const Duration(hours: 1)) wait = const Duration(hours: 1);

    final timer = Timer(wait, ref.invalidateSelf);
    ref.onDispose(timer.cancel);
  }

  return activeRestrictedIds(restrictions, now);
});
