import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../enum/responder_role.dart';
import '/providers/auth_provider.dart';
import '/utils/responder_role_mapping.dart';

final allowedRolesProvider = Provider<List<ResponderRole>>((ref) {
  final dispatcher = ref.watch(currentDispatcherProvider);

  if (dispatcher == null) {
    return const [];
  }

  return allowedResponderRolesFor(dispatcher.department);
});