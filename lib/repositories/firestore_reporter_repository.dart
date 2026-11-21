import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '/enum/verification_status.dart';
import '/models/prank_restriction.dart';
import '/models/reporter_account.dart';
import '/models/reporter_match.dart';
import '/models/reporter_snapshot.dart';
import '/models/reporters_model.dart';
import '/services/clock/app_clock.dart';
import '/utils/reporter_search.dart';
import 'reporter_repository.dart';

class FirestoreReporterRepository implements ReporterRepository {
  final FirebaseFirestore _firestore;

  FirestoreReporterRepository({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _usersCollection =>
      _firestore.collection('users');

  @override
  Future<Map<String, ReportersModel>> getReporters() async {
    final snapshot = await _usersCollection.get();

    return {
      for (final doc in snapshot.docs)
        doc.id: ReportersModel.fromMap(doc.data()),
    };
  }

  @override
  Future<ReporterMatch?> findByContactNumber(
    Set<String> numberVariants,
  ) async {
    if (numberVariants.isEmpty) return null;

    // whereIn accepts up to 30 values; the variants set is at most 5.
    final snapshot = await _usersCollection
        .where('contactNumber', whereIn: numberVariants.toList())
        .limit(1)
        .get();

    if (snapshot.docs.isEmpty) return null;

    final doc = snapshot.docs.first;

    // Same ID convention as getReporters(): the document ID is the userID
    // that reports point at.
    return _toMatch(doc);
  }

  @override
  Stream<List<ReporterMatch>> watchReporterDirectory() {
    return _usersCollection.snapshots().map(
      (snapshot) => [for (final doc in snapshot.docs) _toMatch(doc)],
    );
  }

  @override
  Stream<List<PrankRestriction>> watchPrankRestrictions() {
    // Three small equality / range queries (no composite index) that together
    // cover every kind of block; the list is merged by user ID.
    final queries = <Query<Map<String, dynamic>>>[
      _usersCollection.where('reportingBanned', isEqualTo: true),
      _usersCollection.where(
        'reportingSuspendedUntil',
        isGreaterThan: AppClock.realNow().millisecondsSinceEpoch,
      ),
      _usersCollection.where('deactivationReason', isEqualTo: 'prank_reports'),
    ];

    late final StreamController<List<PrankRestriction>> controller;
    final subs = <StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>[];
    final buckets = [for (final _ in queries) <String, PrankRestriction>{}];
    final ready = List<bool>.filled(queries.length, false);

    void emit() {
      if (controller.isClosed || !ready.every((r) => r)) return;

      final merged = <String, PrankRestriction>{};

      for (final bucket in buckets) {
        merged.addAll(bucket);
      }

      controller.add(merged.values.toList());
    }

    controller = StreamController<List<PrankRestriction>>(
      onListen: () {
        for (var i = 0; i < queries.length; i++) {
          subs.add(
            queries[i].snapshots().listen(
              (snapshot) {
                buckets[i] = {
                  for (final doc in snapshot.docs)
                    doc.id: PrankRestriction.fromUserMap(doc.id, doc.data()),
                };
                ready[i] = true;
                emit();
              },
              onError: controller.addError,
            ),
          );
        }
      },
      onCancel: () async {
        for (final sub in subs) {
          await sub.cancel();
        }
      },
    );

    return controller.stream;
  }

  @override
  Stream<ReporterAccount?> watchReporterAccount(String userId) {
    final id = userId.trim();

    // Firestore throws on an empty document id, and a guest has no account.
    if (id.isEmpty) return Stream.value(null);

    return _usersCollection.doc(id).snapshots().map((doc) {
      final data = doc.data();

      if (!doc.exists || data == null) return null;

      return ReporterAccount.fromMap(data);
    });
  }

  @override
  Stream<ReporterSnapshot?> watchApprovedSnapshot(String userId) {
    final id = userId.trim();

    if (id.isEmpty) return Stream.value(null);

    // Newest first, then the first approval-time copy: filtering here (and
    // not in the query) avoids needing a composite index.
    return _usersCollection
        .doc(id)
        .collection('verifiedSnapshots')
        .orderBy('capturedAt', descending: true)
        .limit(20)
        .snapshots()
        .map((snapshot) {
      for (final doc in snapshot.docs) {
        final data = doc.data();
        final source = data['source'];

        if (source != 'verification' && source != 'legacy') continue;

        return ReporterSnapshot.tryParse({...data, 'snapshotID': doc.id});
      }

      return null;
    });
  }

  ReporterMatch _toMatch(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const <String, dynamic>{};

    return ReporterMatch(
      uid: doc.id,
      fullName: ReportersModel.fromMap(data).fullName,
      contactNumber: (data['contactNumber'] as String?)?.trim() ?? '',
      verificationStatus:
          VerificationStatusEnum.parse(data['verificationStatus']),
    );
  }

  Query<Map<String, dynamic>> _prefix(String field, String prefix, int limit) {
    return _usersCollection
        .where(field, isGreaterThanOrEqualTo: prefix)
        .where(field, isLessThan: '$prefix\uf8ff')
        .limit(limit);
  }

  @override
  Future<List<ReporterMatch>> searchReporters(
    String query, {
    int limit = 8,
  }) async {
    final q = query.trim();
    if (q.length < 2) return const [];

    // "Ignacio, Mel" -> "Ignacio Mel" for matching names.
    final nameQuery = reporterQueryTokens(q).join(' ');

    // Names: the first and last typed word are each tried as a first AND a
    // last name, so "Mel Ignacio", "Ignacio Mel" and "Ignacio, Mel" all
    // find the same account (see namePrefixLookups). Accounts are then kept
    // only if their full name matches every typed word. The user ID is never
    // queried.
    final snapshots = await Future.wait([
      for (final lookup in namePrefixLookups(q))
        _prefix(lookup.field, lookup.prefix, limit).get(),
    ]);

    final byId = <String, ReporterMatch>{};

    for (final snapshot in snapshots) {
      for (final doc in snapshot.docs) {
        byId.putIfAbsent(doc.id, () => _toMatch(doc));
      }
    }

    final matches = byId.values
        .where((m) => reporterNameMatches(m.fullName, nameQuery))
        .toList()
      ..sort((a, b) {
        final rank = reporterMatchRank(fullName: a.fullName, query: q)
            .compareTo(reporterMatchRank(fullName: b.fullName, query: q));

        return rank != 0
            ? rank
            : compareReporterRank(a.fullName, b.fullName, q);
      });

    return matches.take(limit).toList();
  }
}