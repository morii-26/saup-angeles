import 'package:intl/intl.dart';

import '/models/backup/backup_record.dart';

final _count = NumberFormat.decimalPattern();

/// 12345 -> "12,345".
String formatCount(int n) => _count.format(n);

/// 1536 -> "1.5 KB".
String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';

  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

/// "120 reports, 135 responses" / "5,200 audit entries", one per line.
String describeContents(BackupRecord b) {
  final lines = <String>[];

  if (b.parts.contains(BackupPart.reports)) {
    lines.add(
      '${formatCount(b.count('reports'))} reports, '
      '${formatCount(b.count('responses'))} responses',
    );
  }

  if (b.media.hasFiles) {
    lines.add(
      '${formatCount(b.media.files)} '
      '${b.media.files == 1 ? 'photo/video/file' : 'photos, videos and files'}'
      ' (${formatBytes(b.media.bytes)})',
    );
  }

  if (b.media.notSaved > 0) {
    final n = b.media.notSaved;

    lines.add(
      '${formatCount(n)} ${n == 1 ? 'link' : 'links'} could not be saved'
      '${b.media.incomplete ? ' (finishes in the next backup)' : ''}',
    );
  }

  if (b.parts.contains(BackupPart.audits)) {
    lines.add('${formatCount(b.count('audit_logs'))} audit entries');
  }

  return lines.join('\n');
}
