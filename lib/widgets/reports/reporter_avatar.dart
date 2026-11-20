import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/reporter_snapshot.dart';
import '/providers/reporter_verification_provider.dart';
import '/utils/initials.dart';
import '/widgets/common/user_avatar.dart';

/// The reporter's profile picture, or their initials for a guest, an account
/// with no picture, or a picture that cannot be loaded. Used by the report
/// dialog of both dashboards and by the verification dialog.
///
/// With a [snapshot] that froze the picture, the FROZEN copy is shown and the
/// live account is not consulted at all, so changing or deleting the picture
/// later cannot alter it, while the incident is open or after it is resolved.
/// Without one (a guest, or a copy taken before pictures were frozen) it reads
/// the live `profileURL` on `users/{userID}`, as before.
class ReporterAvatar extends ConsumerWidget {
  const ReporterAvatar({
    super.key,
    required this.userID,
    this.name = '',
    this.radius = 28,
    this.snapshot,
  });

  final String userID;

  /// Reporter's display name, used for the initials fallback.
  final String name;
  final double radius;

  /// The saved copy of the profile this picture belongs to, if any.
  final ReporterSnapshot? snapshot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = userID.trim();
    final initials = initialsOf(name);

    final frozen = snapshot;

    if (frozen != null && frozen.hasFrozenPhoto) {
      final path = frozen.photoPath;
      final url =
          path.isEmpty ? null : ref.watch(reporterPhotoUrlProvider(path)).value;

      return Tooltip(
        message: 'Reporter profile picture, as saved when the profile was '
            'locked',
        child: UserAvatar(photoUrl: url, radius: radius, initials: initials),
      );
    }

    if (id.isEmpty) {
      return UserAvatar(photoUrl: null, radius: radius, initials: initials);
    }

    final raw = ref.watch(
      reporterAccountProvider(id).select((a) => a.value?.photo ?? ''),
    );

    final url = raw.isEmpty
        ? null
        : ref.watch(reporterPhotoUrlProvider(raw)).value;

    return Tooltip(
      message: 'Reporter profile picture',
      child: UserAvatar(photoUrl: url, radius: radius, initials: initials),
    );
  }
}
