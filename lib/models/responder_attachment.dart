import '/utils/epoch_millis.dart';

enum ResponderAttachmentKind { image, video, audio, pdf, other }

/// One entry of `responses/{id}.responderAttachments`, uploaded by the
/// assigned responder from the mobile app:
///
/// ```
/// { contentType, fileName, uploadedAt, uploadedBy, url }
/// ```
///
/// `uploadedAt` is epoch milliseconds (an int); `url` is the Firebase Storage
/// download URL. Entries without a URL are skipped.
class ResponderAttachment {
  /// As stored: 'image', 'pdf', 'audio', 'video' or a MIME type such as
  /// 'image/jpeg'. May be empty on older entries ([kind] then reads the file
  /// name instead).
  final String contentType;
  final String fileName;
  final DateTime? uploadedAt;

  /// The responder's id (not a name).
  final String uploadedBy;
  final String url;

  const ResponderAttachment({
    required this.url,
    required this.fileName,
    this.contentType = '',
    this.uploadedAt,
    this.uploadedBy = '',
  });

  static const _imageExtensions = {
    'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'heic',
  };
  static const _videoExtensions = {'mp4', 'm4v', 'mov', 'webm', 'mkv'};
  static const _audioExtensions = {
    'mp3', 'm4a', 'aac', 'wav', 'ogg', 'oga', 'opus', 'flac', '3gp', 'amr',
  };

  ResponderAttachmentKind get kind {
    final type = contentType.toLowerCase();

    if (type.contains('image') || type.contains('photo')) {
      return ResponderAttachmentKind.image;
    }
    if (type.contains('pdf')) return ResponderAttachmentKind.pdf;
    if (type.contains('audio') ||
        type.contains('voice') ||
        type.contains('recording')) {
      return ResponderAttachmentKind.audio;
    }
    if (type.contains('video')) return ResponderAttachmentKind.video;

    final name = fileName.toLowerCase();
    final dot = name.lastIndexOf('.');

    if (dot == -1 || dot == name.length - 1) {
      return ResponderAttachmentKind.other;
    }

    final ext = name.substring(dot + 1);

    if (_imageExtensions.contains(ext)) return ResponderAttachmentKind.image;
    if (ext == 'pdf') return ResponderAttachmentKind.pdf;
    if (_audioExtensions.contains(ext)) return ResponderAttachmentKind.audio;
    if (_videoExtensions.contains(ext)) return ResponderAttachmentKind.video;

    return ResponderAttachmentKind.other;
  }

  static String _string(Object? raw) => raw is String ? raw.trim() : '';

  /// The last path segment of a Firebase Storage URL
  /// (`.../o/responses%2Fabc%2Fphoto.jpg?alt=media` -> `photo.jpg`), used
  /// when an entry has no file name.
  static String _nameFromUrl(String url) {
    final uri = Uri.tryParse(url);

    if (uri == null) return '';

    String path;

    try {
      path = Uri.decodeComponent(uri.path);
    } catch (_) {
      path = uri.path;
    }

    final cut = path.lastIndexOf('/');

    return cut == -1 ? path : path.substring(cut + 1);
  }

  static ResponderAttachment? tryParse(Object? raw) {
    if (raw is! Map) return null;

    final url = _string(raw['url']);

    if (url.isEmpty) return null;

    final ms = parseEpochMillis(raw['uploadedAt']);
    final name = _string(raw['fileName']);

    return ResponderAttachment(
      url: url,
      fileName: name.isEmpty ? _nameFromUrl(url) : name,
      contentType: _string(raw['contentType']),
      uploadedAt:
          ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms),
      uploadedBy: _string(raw['uploadedBy']),
    );
  }

  /// Every readable attachment, newest first. Undated ones go last.
  static List<ResponderAttachment> parseAll(List<dynamic> raw) {
    final indexed = <({int index, ResponderAttachment item})>[];

    for (var i = 0; i < raw.length; i++) {
      final item = tryParse(raw[i]);

      if (item != null) indexed.add((index: i, item: item));
    }

    indexed.sort((a, b) {
      final x = a.item.uploadedAt;
      final y = b.item.uploadedAt;

      if (x != null && y != null) {
        final byDate = y.compareTo(x);

        if (byDate != 0) return byDate;
      } else if (x != null) {
        return -1;
      } else if (y != null) {
        return 1;
      }

      return b.index.compareTo(a.index);
    });

    return [for (final entry in indexed) entry.item];
  }
}
