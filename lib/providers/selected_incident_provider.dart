import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/state/selected_incident_state.dart';
import '/viewmodels/selected_incident_viewmodel.dart';

final selectedIncidentProvider =
    NotifierProvider<SelectedIncidentViewModel, SelectedIncidentState>(
  SelectedIncidentViewModel.new,
);