import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

import '/models/backup/backup_audience.dart';
import '/models/backup/backup_record.dart';
import '/models/backup/backup_status.dart';
import 'backup_repository.dart';

class FirestoreBackupRepository implements BackupRepository {
  final FirebaseFirestore? _firestoreOverride;
  final FirebaseFunctions? _functionsOverride;

  FirestoreBackupRepository({
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
  })  : _firestoreOverride = firestore,
        _functionsOverride = functions;

  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  FirebaseFunctions get _functions =>
      _functionsOverride ?? FirebaseFunctions.instance;

  // Backing up or restoring thousands of documents can take minutes; the
  // default 60 second client timeout would give up while the server is still
  // working. The functions themselves allow 9 minutes.
  HttpsCallable _callable(String name) => _functions.httpsCallable(
        name,
        options: HttpsCallableOptions(timeout: const Duration(minutes: 9)),
      );

  @override
  Stream<List<BackupRecord>> watchBackups(BackupAudience audience) {
    final collection = _firestore.collection('backups');

    // The dispatcher query carries BOTH filters the security rule checks, and
    // sorts on the device so it needs no composite index.
    final Query<Map<String, dynamic>> query = audience.isSuperAdmin
        ? collection.orderBy('createdAt', descending: true).limit(200)
        : collection
            .where('scope', isEqualTo: 'dispatcher')
            .where('serviceID', isEqualTo: audience.serviceID);

    return query.snapshots().map((snapshot) {
      final records = [
        for (final doc in snapshot.docs)
          BackupRecord.fromMap(doc.data(), doc.id),
      ];

      records.sort((a, b) {
        final at = a.createdAt ?? DateTime.now();
        final bt = b.createdAt ?? DateTime.now();
        return bt.compareTo(at);
      });

      return records;
    });
  }

  @override
  Stream<BackupStatus> watchStatus(BackupAudience audience) {
    // A single document read by id: the rule allows it for a Super Admin and
    // for a dispatcher whose station it is.
    return _firestore
        .collection('backup_status')
        .doc(backupStatusKey(audience))
        .snapshots()
        .map((doc) => BackupStatus.fromMap(doc.data()));
  }

  @override
  Future<void> setSchedule({bool? enabled, int? hour, int? minute}) async {
    await _callable('setBackupSchedule').call({
      if (enabled != null) 'enabled': enabled,
      if (hour != null && minute != null) ...{'hour': hour, 'minute': minute},
    });
  }

  @override
  Future<void> createBackup(Set<BackupPart> parts) async {
    // FirebaseFunctionsException is deliberately not wrapped: the ViewModel
    // turns its server message into text for the person.
    await _callable('createBackup').call({
      'parts': [for (final p in parts) p.code],
    });
  }

  @override
  Future<RestoreResult> restore({
    required String backupId,
    required Set<BackupPart> parts,
    required RestoreMode mode,
    required bool dryRun,
  }) async {
    final result = await _callable('restoreBackup').call({
      'backupId': backupId,
      'parts': [for (final p in parts) p.code],
      'mode': mode.code,
      'dryRun': dryRun,
    });

    return RestoreResult.fromMap(Map<String, dynamic>.from(result.data as Map));
  }

  @override
  Future<BackupDownloadLink> downloadLink(
    String backupId, {
    bool bundle = false,
  }) async {
    final result = await _callable('getBackupDownloadUrl').call({
      'backupId': backupId,
      if (bundle) 'format': 'zip',
    });
    final data = Map<String, dynamic>.from(result.data as Map);

    return BackupDownloadLink(
      url: data['url'] as String,
      filename: data['filename'] as String? ??
          (bundle ? 'backup.zip' : 'backup.ndjson'),
    );
  }

  @override
  Future<void> deleteBackup(String backupId) async {
    await _callable('deleteBackup').call({'backupId': backupId});
  }
}
