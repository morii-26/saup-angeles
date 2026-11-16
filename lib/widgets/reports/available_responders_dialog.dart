import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/providers/available_responders_page_provider.dart';
import '/providers/responder_assignment_provider.dart';
import '/state/responder_assignment_state.dart';
import '/utils/app_colors.dart';
import '/viewmodels/responder_assignment_viewmodel.dart';
import '/widgets/common/dialog_kit.dart';
import '/widgets/dispatch/team_leader_badge.dart';
import '/widgets/reports/responder_pagination_bar.dart';

/// View-only list of the responders who are available right now (active,
/// same department, not currently dispatched), 10 per page. Live: someone
/// dispatched by another dispatcher drops off the list immediately.
///
/// Deliberately has no Dispatch action — dispatching happens from a
/// report's detail dialog (see ResponderSelectorDialog).
class AvailableRespondersDialog extends ConsumerStatefulWidget {
  const AvailableRespondersDialog({super.key});

  @override
  ConsumerState<AvailableRespondersDialog> createState() =>
      _AvailableRespondersDialogState();
}

class _AvailableRespondersDialogState
    extends ConsumerState<AvailableRespondersDialog> {
  late final ResponderAssignmentViewModel _vm;
  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();

    // Grab the notifier now: `ref` can't be used inside dispose().
    _vm = ref.read(responderAssignmentProvider.notifier);

    // Providers can't be modified during the build phase, so start after
    // the first frame. This also resets search/page for a fresh session.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      _vm.watchAvailableResponders();
    });
  }

  @override
  void dispose() {
    _vm.stopWatching();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(responderAssignmentProvider);
    final page = ref.watch(availableRespondersPageProvider);

    return AppDialogShell(
      title: 'Available Responders',
      subtitle: 'Responders who can be sent out right now. To assign one, '
          'open a report and press "Assign a Responder".',
      badges: [
        DialogStatusBadge(
          label: '${state.responders.length} available now',
          tone: state.responders.isEmpty
              ? DialogTone.warning
              : DialogTone.success,
        ),
      ],
      icon: Icons.groups_outlined,
      iconColor: AppColors.active,
      size: AppDialogSize.standard,
      actions: [
        DialogButton(
          label: 'Close',
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _searchController,
            onChanged: _vm.setSearchQuery,
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Search by name or responder ID',
              prefixIcon: const Icon(Icons.search, size: 20),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
          const SizedBox(height: 14),
          _buildList(state, page),
          if (page.totalItems > 0) ...[
            const SizedBox(height: 8),
            ResponderPaginationBar(
              page: page,
              onPrevious: () => _vm.setPage(page.currentPage - 1),
              onNext: () => _vm.setPage(page.currentPage + 1),
            ),
          ],
          if (state.errorMessage != null) ...[
            const SizedBox(height: 16),
            DialogCallout(
              tone: DialogTone.danger,
              message: state.errorMessage!,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildList(ResponderAssignmentState state, ResponderPage page) {
    if (state.isLoading && state.responders.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (page.totalItems == 0) {
      final searching = state.searchQuery.trim().isNotEmpty;

      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
        child: Center(
          child: Text(
            searching
                ? 'No available responder matches your search.'
                : 'No responders are available right now. Try again in a moment.',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 14, color: AppColors.text2),
          ),
        ),
      );
    }

    final responders = page.items;

    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      itemCount: responders.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final responder = responders[index];

        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.dashBg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Text(
                          responder.fullName,
                          softWrap: true,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.text1,
                          ),
                        ),
                        if (responder.isTeamLeader)
                          const TeamLeaderBadge(compact: true),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        responder.responderCode,
                        responder.role.displayName,
                        responder.contactNumber,
                      ].where((part) => part.trim().isNotEmpty).join(' · '),
                      softWrap: true,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.text2,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.green.withAlpha(24),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: Colors.green.shade600),
                ),
                child: Text(
                  'Available',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Colors.green.shade700,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}