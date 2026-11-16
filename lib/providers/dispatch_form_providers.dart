import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../enum/responder_role.dart';
import '/providers/auth_provider.dart';
import '/utils/responder_role_mapping.dart';

/// The set of responder roles the currently signed-in dispatcher is allowed
/// to create. Empty if there's no authenticated dispatcher. The
/// "create responder" dropdown should watch this directly rather than the
/// full ResponderRole.values list.
final availableResponderRolesProvider = Provider<List<ResponderRole>>((ref) {
  final dispatcher = ref.watch(currentDispatcherProvider);

  if (dispatcher == null) {
    return const [];
  }

  return allowedResponderRolesFor(dispatcher.department);
});