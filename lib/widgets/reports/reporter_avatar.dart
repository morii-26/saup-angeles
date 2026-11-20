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
/// With a [snapshot] whose picture capture ran (`photoCaptured`), the saved
/// picture is shown and the live account is NEVER consulted (not even to fill
/// a gap), so changing or deleting the picture later cannot alter it, while
/// the incident is open or after it is resolved. Such a snapshot with no saved
/// picture shows the initials.
///
/// Only legacy reports read the live `profileURL` on `users/{userID}`: no
/// snapshot at all (or its copy is still being written), or a snapshot taken
/// before pictures were frozen (`photoCaptured` false). The live picture is
/// the best available for those, and it can differ from the one at filing.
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

    if (frozen != null && frozen.photoCaptured) {
      // 1) the archived copy; 2) when the server could not copy it (path is
      // empty), the picture value that was on the account at that moment,
      // which is still far better than initials. The LIVE account is never
      // consulted here.
      final shown = frozen.photoPath.isNotEmpty
          ? frozen.photoPath
          : frozen.photoSource;

      final url = shown.isEmpty
          ? null
          : ref.watch(reporterPhotoUrlProvider(shown)).value;

      return Tooltip(
        message: 'Reporter profile picture, as saved in the locked profile '
            'copy',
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