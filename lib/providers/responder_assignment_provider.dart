import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/state/responder_assignment_state.dart';
import '/viewmodels/responder_assignment_viewmodel.dart';

final responderAssignmentProvider =
    NotifierProvider<ResponderAssignmentViewModel, ResponderAssignmentState>(
  ResponderAssignmentViewModel.new,
);