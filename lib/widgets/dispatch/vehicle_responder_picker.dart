import 'package:flutter/material.dart';

import '/models/responder_model.dart';
import '/models/team_model.dart';
import '/models/vehicle_model.dart';
import '/utils/app_colors.dart';
import '/utils/responder_search.dart';
import 'team_leader_badge.dart';

/// Searchable, multi-select list of responders for a vehicle crew.
///
/// The search box matches name, responder ID / code, badge, rank, unit AND
/// TEAM NAME, so typing "Alpha" lists everyone on Alpha Team and "Select all
/// shown" ticks the whole team in one go. Search runs locally on the lists
/// the dashboard already holds (no Firestore reads).
///
/// Responders who are out on an incident can't be moved (the vehicle
/// transaction refuses them), so they are listed but not selectable.
class VehicleResponderPicker extends StatefulWidget {
  /// Everyone who may be added (already filtered to this station/department
  /// and to people not yet on the vehicle).
  final List<ResponderModel> responders;
  final Map<String, TeamModel> teamsById;
  final Map<String, VehicleModel> vehiclesById;

  /// Selected responder ids.
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;
  final bool enabled;

  const VehicleResponderPicker({
    super.key,
    required this.responders,
    required this.teamsById,
    required this.vehiclesById,
    required this.selected,
    required this.onChanged,
    this.enabled = true,
  });

  @override
  State<VehicleResponderPicker> createState() => _VehicleResponderPickerState();
}

class _VehicleResponderPickerState extends State<VehicleResponderPicker> {
  final _controller = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _teamName(ResponderModel r) =>
      widget.teamsById[r.teamID]?.teamName ?? '';

  List<ResponderModel> _matches() {
    final q = normalizeSearchQuery(_query);

    if (q.isEmpty) return widget.responders;

    return widget.responders
        .where((r) => responderMatchesSearch(r, q, teamName: _teamName(r)))
        .toList();
  }

  void _toggle(String id, bool on) {
    final next = {...widget.selected};

    on ? next.add(id) : next.remove(id);
    widget.onChanged(next);
  }

  void _toggleAllShown(List<ResponderModel> selectable, bool allSelected) {
    final next = {...widget.selected};
    final ids = selectable.map((r) => r.id);

    allSelected ? next.removeAll(ids) : next.addAll(ids);
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final matches = _matches();
    final selectable = matches.where((r) => !r.isOnIncident).toList();
    final allSelected = selectable.isNotEmpty &&
        selectable.every((r) => widget.selected.contains(r.id));
    final searching = normalizeSearchQuery(_query).isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _controller,
          enabled: widget.enabled,
          onChanged: (v) => setState(() => _query = v),
          decoration: InputDecoration(
            isDense: true,
            hintText: 'Search by name, responder ID or team name',
            prefixIcon: const Icon(Icons.search, size: 20),
            suffixIcon: _query.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () {
                      _controller.clear();
                      setState(() => _query = '');
                    },
                  ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                searching
                    ? '${matches.length} of ${widget.responders.length} '
                        'responders'
                    : '${widget.responders.length} responders',
                style: const TextStyle(fontSize: 12.5, color: AppColors.text2),
              ),
            ),
            TextButton(
              onPressed: widget.enabled && selectable.isNotEmpty
                  ? () => _toggleAllShown(selectable, allSelected)
                  : null,
              child: Text(
                allSelected
                    ? 'Clear shown'
                    : 'Select all shown (${selectable.length})',
              ),
            ),
          ],
        ),
        Container(
          constraints: const BoxConstraints(maxHeight: 260),
          decoration: BoxDecoration(
            color: AppColors.dashBg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppColors.border),
          ),
          child: matches.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(20),
                  child: Center(
                    child: Text(
                      searching
                          ? 'No responder or team matches "${_query.trim()}".'
                          : 'No responders to show.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 13.5,
                        color: AppColors.text2,
                      ),
                    ),
                  ),
                )
              : ListView.separated(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  itemCount: matches.length,
                  separatorBuilder: (_, __) =>
                      const Divider(height: 1, color: AppColors.border),
                  itemBuilder: (context, index) => _row(matches[index]),
                ),
        ),
      ],
    );
  }

  Widget _row(ResponderModel r) {
    final team = _teamName(r);
    final onVehicle = widget.vehiclesById[r.assignedVehicleID]?.vehicleName;
    final blocked = r.isOnIncident;

    final subtitle = [
      if (r.responderCode.isNotEmpty) r.responderCode,
      r.role.displayName,
      if (team.isNotEmpty) 'Team $team',
      if (onVehicle != null) 'on $onVehicle',
      if (blocked) 'On an incident',
    ].join(' · ');

    return CheckboxListTile(
      dense: true,
      controlAffinity: ListTileControlAffinity.leading,
      value: widget.selected.contains(r.id),
      onChanged: widget.enabled && !blocked
          ? (on) => _toggle(r.id, on ?? false)
          : null,
      title: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: [
          Text(
            r.fullName,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppColors.text1,
            ),
          ),
          if (r.isTeamLeader) const TeamLeaderBadge(compact: true),
        ],
      ),
      subtitle: Text(
        subtitle,
        style: const TextStyle(fontSize: 12.5, color: AppColors.text2),
      ),
    );
  }
}
