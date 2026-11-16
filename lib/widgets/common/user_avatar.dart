import 'package:flutter/material.dart';

import '/utils/app_colors.dart';

/// Round profile picture with a brand-colored fallback (no photo yet, still
/// loading, or the image failed to load). The fallback is the person's
/// [initials] when given, otherwise a person icon. Used by the sidebar, the
/// Profile tab and the report dialog so they always match.
class UserAvatar extends StatelessWidget {
  const UserAvatar({
    super.key,
    required this.photoUrl,
    this.radius = 20,
    this.initials,
  });

  final String? photoUrl;
  final double radius;

  /// 1-2 letters shown on the fallback (see `initialsOf`). null / empty keeps
  /// the person icon.
  final String? initials;

  @override
  Widget build(BuildContext context) {
    final letters = initials?.trim() ?? '';

    final fallback = Container(
      color: AppColors.brand,
      alignment: Alignment.center,
      child: letters.isEmpty
          ? Icon(Icons.person, color: Colors.white, size: radius * 1.1)
          : Text(
              letters,
              style: TextStyle(
                color: Colors.white,
                fontSize: radius * 0.8,
                fontWeight: FontWeight.w700,
                height: 1,
              ),
            ),
    );

    final url = photoUrl;

    return SizedBox(
      width: radius * 2,
      height: radius * 2,
      child: ClipOval(
        child: (url == null || url.isEmpty)
            ? fallback
            : Image.network(
                url,
                fit: BoxFit.cover,
                // Firebase Storage buckets don't send CORS headers by
                // default. Without this, CanvasKit can't draw the image on
                // web; with it, Flutter falls back to a plain <img> element.
                webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
                errorBuilder: (_, __, ___) => fallback,
                loadingBuilder: (context, child, progress) =>
                    progress == null ? child : fallback,
              ),
      ),
    );
  }
}