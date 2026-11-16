enum AttachmentKind { image, video, audio, unknown }

class ReportAttachment {
  final String url;
  final AttachmentKind kind;
  final String? name;

  const ReportAttachment({
    required this.url,
    required this.kind,
    this.name,
  });

  static ReportAttachment? tryParse(dynamic raw) {
    String? url;
    String? hint;
    String? name;

    if (raw is String) {
      url = raw;
    } else if (raw is Map) {
      url = _firstString(raw, ['url', 'downloadURL', 'downloadUrl', 'link']);
      hint = _firstString(raw, ['type', 'mimeType', 'contentType', 'kind']);
      name = _firstString(raw, ['name', 'fileName']);
    }

    url = url?.trim();
    if (url == null || url.isEmpty) return null;

    return ReportAttachment(
      url: url,
      kind: _kindFromHint(hint) ?? _kindFromUrl(url),
      name: name,
    );
  }

  static String? _firstString(Map map, List<String> keys) {
    for (final key in keys) {
      final value = map[key];
      if (value is String && value.trim().isNotEmpty) return value;
    }
    return null;
  }

  static AttachmentKind? _kindFromHint(String? hint) {
    if (hint == null) return null;

    final value = hint.toLowerCase();

    if (value.contains('image') || value.contains('photo')) {
      return AttachmentKind.image;
    }
    if (value.contains('video')) return AttachmentKind.video;
    if (value.contains('audio') ||
        value.contains('voice') ||
        value.contains('recording')) {
      return AttachmentKind.audio;
    }

    return null;
  }

  static const _imageExtensions = {
    'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp',
  };
  static const _videoExtensions = {
    'mp4', 'm4v', 'mov', 'webm', 'mkv',
  };
  static const _audioExtensions = {
    'mp3', 'm4a', 'aac', 'wav', 'ogg', 'oga', 'opus', 'flac', '3gp', 'amr',
  };

  static AttachmentKind _kindFromUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return AttachmentKind.unknown;

    // Firebase Storage URLs look like
    //   .../o/reports%2Fabc%2Fphoto.jpg?alt=media&token=...
    // so decode the path (the query string is already excluded by `.path`).
    String path;
    try {
      path = Uri.decodeComponent(uri.path).toLowerCase();
    } catch (_) {
      path = uri.path.toLowerCase();
    }

    final dot = path.lastIndexOf('.');
    if (dot == -1 || dot == path.length - 1) return AttachmentKind.unknown;

    final ext = path.substring(dot + 1);

    if (_imageExtensions.contains(ext)) return AttachmentKind.image;
    if (_videoExtensions.contains(ext)) return AttachmentKind.video;
    if (_audioExtensions.contains(ext)) return AttachmentKind.audio;

    return AttachmentKind.unknown;
  }
}