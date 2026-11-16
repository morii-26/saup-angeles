import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/providers/reporter_verification_provider.dart';
import '/utils/initials.dart';
import '/widgets/common/user_avatar.dart';

/// The reporter's profile picture (`profileURL` on `users/{userID}`), or their
/// initials for a guest, an account with no picture, or a picture that cannot
/// be loaded. Used by the report dialog of both
/// dashboards.
class ReporterAvatar extends ConsumerWidget {
  const ReporterAvatar({
    super.key,
    required this.userID,
    this.name = '',
    this.radius = 28,
  });

  final String userID;

  /// Reporter's display name, used for the initials fallback.
  final String name;
  final double radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = userID.trim();
    final initials = initialsOf(name);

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
