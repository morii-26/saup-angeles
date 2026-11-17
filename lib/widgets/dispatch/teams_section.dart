import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/team_model.dart';
import '/providers/dispatch_provider.dart';
import '/providers/team_provider.dart';
import '/utils/app_colors.dart';
import '/widgets/common/app_dialog.dart';
import 'sub_leader_badge.dart';
import 'team_leader_badge.dart';
import 'team_name_dialog.dart';
import 'team_roster_dialog.dart';
import '/utils/glass_dashboard_theme.dart';

/// The Teams card on the Responders tab: every team of the dispatcher's
/// station with its leader and member count, a Create Team button, and a
/// Manage button that opens the roster.
class TeamsSection extends ConsumerWidget {
  const TeamsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(teamProvider);
    final responders = ref.watch(dispatchProvider.select((s) => s.responders));
    final nameById = {for (final r in responders) r.id: r.fullName};

    return Container(
      decoration: panelDecoration(context, radius: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Teams',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
                ElevatedButton.icon(
                  onPressed: () => showAppDialog(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => const TeamNameDialog(),
                  ),
                  icon: const Icon(Icons.group_add_outlined),
                  label: const Text('Create Team'),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          if (state.loadError != null)
            Padding(
              padding: const EdgeInsets.all(18),
              child: Text(
                state.loadError!,
                style: const TextStyle(color: AppColors.error),
              ),
            )
          else if (state.isLoading && state.teams.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (state.teams.isEmpty)
            const _EmptyTeams()
          else
            for (var i = 0; i < state.teams.length; i++) ...[
              if (i > 0) const Divider(height: 1),
              _TeamRow(team: state.teams[i], nameById: nameById),
            ],
        ],
      ),
    );
  }
}

class _EmptyTeams extends StatelessWidget {
  const _EmptyTeams();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 40),
      child: Center(
        child: Column(
          children: [
            Icon(Icons.groups_outlined, size: 44, color: AppColors.text3),
            SizedBox(height: 10),
            Text(
              'No teams yet',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppColors.text2,
              ),
            ),
            SizedBox(height: 4),
            Text(
              'Create a team, then add responders to it.',
              style: TextStyle(color: AppColors.text3),
            ),
          ],
        ),
      ),
    );
  }
}

class _TeamRow extends StatelessWidget {
  final TeamModel team;
  final Map<String, String> nameById;

  const _TeamRow({required this.team, required this.nameById});

  @override
  Widget build(BuildContext context) {
    final leaderName = nameById[team.teamLeaderID];
    final subLeaderName = nameById[team.subLeaderID];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      child: Row(
        children: [
          const Icon(Icons.groups_outlined, color: AppColors.slateLight),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  team.teamName,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.text1,
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Text(
                      '${team.memberCount} '
                      '${team.memberCount == 1 ? 'member' : 'members'}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.text2,
                      ),
                    ),
                    if (team.hasLeader) ...[
                      const TeamLeaderBadge(compact: true),
                      Text(
                        leaderName ?? 'Unknown responder',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.text1,
                        ),
                      ),
                    ] else
                      const Text(
                        'No leader assigned',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppColors.warning,
                        ),
                      ),
                    if (team.hasSubLeader) ...[
                      const SubLeaderBadge(compact: true),
                      Text(
                        subLeaderName ?? 'Unknown responder',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.text1,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          OutlinedButton.icon(
            onPressed: () => showAppDialog(
              context: context,
              builder: (_) => TeamRosterDialog(teamId: team.id),
            ),
            icon: const Icon(Icons.manage_accounts_outlined, size: 18),
            label: const Text('Manage'),
          ),
        ],
      ),
    );
  }
}
