import 'package:cloud_firestore/cloud_firestore.dart';

/// What a backup can contain. `code` is the contract with functions/backup.js.
enum BackupPart {
  reports(
    'reports',
    'Reports',
    'Every report and each service\'s response to it (dispatch, status, '
        'notes).',
  ),
  audits(
    'audits',
    'Audit logs',
    'The record of who did what in the system.',
  );

  const BackupPart(this.code, this.label, this.description);

  final String code;
  final String label;
  final String description;

  static BackupPart? fromCode(String code) {
    for (final part in values) {
      if (part.code == code) return part;
    }
    return null;
  }
}

enum RestoreMode {
  /// Only bring back what has been deleted since the backup.
  missing('missing'),

  /// Also put changed reports back the way they were in the backup.
  overwrite('overwrite');

  const RestoreMode(this.code);

  final String code;
}

/// One row of the `backups` collection (written only by Cloud Functions).
class BackupRecord {
  final String id;

  /// 'superAdmin' (whole system) or 'dispatcher' (one station).
  final String scope;
  final String serviceID;
  final List<BackupPart> parts;

  /// Documents per collection: reports, responses, audit_logs.
  final Map<String, int> counts;
  final int sizeBytes;

  /// 'manual', 'pre_restore' (the safety copy taken before an overwriting
  /// restore) or 'daily' (the automatic daily backup).
  final String label;
  final String createdByName;

  /// Real (server) time the backup was saved. Orders the list; never moved
  /// by the dashboard clock.
  final DateTime? createdAt;

  /// The same moment by the dashboard clock (custom date and time when one is
  /// set). Missing on backups made before this existed.
  final DateTime? appCreatedAt;

  /// The pictures, videos and other files saved INSIDE this backup (not just
  /// their links). Empty for backups made before media was archived.
  final BackupMedia media;

  const BackupRecord({
    required this.id,
    required this.scope,
    required this.serviceID,
    required this.parts,
    required this.counts,
    required this.sizeBytes,
    required this.label,
    required this.createdByName,
    required this.createdAt,
    this.appCreatedAt,
    this.media = const BackupMedia(),
  });

  /// The time to show people: the dashboard clock's, else the real one.
  DateTime? get savedAt => appCreatedAt ?? createdAt;

  /// Documents plus the media they point at.
  int get totalBytes => sizeBytes + media.bytes;

  bool get isSafetyCopy => label == 'pre_restore';
  bool get isAutomatic => label == 'daily';
  bool get isStationBackup => scope == 'dispatcher';

  int count(String collection) => counts[collection] ?? 0;

  factory BackupRecord.fromMap(Map<String, dynamic> map, String id) {
    final rawCounts = map['counts'];

    return BackupRecord(
      id: id,
      scope: map['scope'] as String? ?? 'superAdmin',
      serviceID: map['serviceID'] as String? ?? '',
      parts: [
        for (final code in (map['parts'] as List<dynamic>? ?? const []))
          if (BackupPart.fromCode(code as String) case final part?) part,
      ],
      counts: rawCounts is Map
          ? {
              for (final e in rawCounts.entries)
                e.key as String: (e.value as num).toInt(),
            }
          : const {},
      sizeBytes: (map['sizeBytes'] as num?)?.toInt() ?? 0,
      label: map['label'] as String? ?? 'manual',
      createdByName: map['createdByName'] as String? ?? '',
      createdAt: (map['createdAt'] as Timestamp?)?.toDate(),
      appCreatedAt: (map['appCreatedAt'] as Timestamp?)?.toDate(),
      media: BackupMedia.fromMap(map['media']),
    );
  }
}

/// The media saved inside one backup (`backups/{id}.media`, written by
/// functions/backup_media.js).
class BackupMedia {
  /// Links that point at a file saved in the backup.
  final int archived;

  /// Distinct files saved (one file can be linked from several records).
  final int files;
  final int bytes;

  /// Links whose file was already gone when the backup ran.
  final int missing;

  /// Links that were not saved: too large, an outside address, not in the
  /// app's media folders, or the time allowed ran out.
  final int skipped;

  /// The time allowed ran out, so a later backup will finish the job.
  final bool incomplete;

  const BackupMedia({
    this.archived = 0,
    this.files = 0,
    this.bytes = 0,
    this.missing = 0,
    this.skipped = 0,
    this.incomplete = false,
  });

  bool get hasFiles => files > 0;

  /// Links that could not be kept in the backup.
  int get notSaved => missing + skipped;

  factory BackupMedia.fromMap(Object? raw) {
    if (raw is! Map) return const BackupMedia();

    int n(String key) => (raw[key] as num?)?.toInt() ?? 0;

    return BackupMedia(
      archived: n('archived'),
      files: n('blobs'),
      bytes: n('bytes'),
      missing: n('missing'),
      skipped: n('skipped'),
      incomplete: raw['incomplete'] == true,
    );
  }
}

/// What a restore did (or, for a preview, would do) to one collection.
class CollectionRestoreStats {
  /// Documents in the backup for this collection.
  final int total;

  /// Deleted since the backup: will be / were recreated.
  final int missing;

  /// Still there but different from the backup.
  final int changed;
  final int unchanged;
  final int written;

  /// Left out: another station's data, or created again meanwhile.
  final int skipped;

  /// Responses whose report no longer exists.
  final int orphaned;
  final int failed;

  const CollectionRestoreStats({
    this.total = 0,
    this.missing = 0,
    this.changed = 0,
    this.unchanged = 0,
    this.written = 0,
    this.skipped = 0,
    this.orphaned = 0,
    this.failed = 0,
  });

  factory CollectionRestoreStats.fromMap(Map<String, dynamic> map) {
    int n(String key) => (map[key] as num?)?.toInt() ?? 0;

    return CollectionRestoreStats(
      total: n('total'),
      missing: n('missing'),
      changed: n('changed'),
      unchanged: n('unchanged'),
      written: n('written'),
      skipped: n('skipped'),
      orphaned: n('orphaned'),
      failed: n('failed'),
    );
  }
}

class RestoreResult {
  final bool dryRun;
  final RestoreMode mode;
  final Map<String, CollectionRestoreStats> stats;

  /// The automatic copy of the current reports taken before an overwrite.
  final String? safetyBackupId;

  const RestoreResult({
    required this.dryRun,
    required this.mode,
    required this.stats,
    this.safetyBackupId,
  });

  int get failed => stats.values.fold(0, (sum, s) => sum + s.failed);

  factory RestoreResult.fromMap(Map<String, dynamic> map) {
    final raw = Map<String, dynamic>.from(map['stats'] as Map? ?? const {});

    return RestoreResult(
      dryRun: map['dryRun'] as bool? ?? false,
      mode: map['mode'] == 'overwrite'
          ? RestoreMode.overwrite
          : RestoreMode.missing,
      stats: {
        for (final e in raw.entries)
          e.key: CollectionRestoreStats.fromMap(
            Map<String, dynamic>.from(e.value as Map),
          ),
      },
      safetyBackupId: map['safetyBackupId'] as String?,
    );
  }
}

class BackupDownloadLink {
  final String url;
  final String filename;

  const BackupDownloadLink({required this.url, required this.filename});
}
