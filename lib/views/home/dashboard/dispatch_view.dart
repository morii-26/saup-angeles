import 'package:flutter/material.dart';
import '/utils/app_colors.dart';
import '/widgets/dispatch/dispatch_action.dart';
import '/widgets/dispatch/responder_summary_card.dart';
import '/widgets/dispatch/responder_table.dart';
import '/widgets/dispatch/teams_section.dart';
import '/widgets/dispatch/vehicles_section.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../enum/responder_role.dart';
import '/providers/dispatch_provider.dart';
import '/providers/allowed_roles_provider.dart';
import '/providers/auth_provider.dart';
import '/enum/emergency_type.dart';
import '/state/dispatch_state.dart';
import '/utils/glass_dashboard_theme.dart';
import '/widgets/glass/glass_dropdown.dart';

class DispatchView extends ConsumerStatefulWidget {
  const DispatchView({super.key});

  @override
  ConsumerState<DispatchView> createState() => _DispatchViewState();
}

class _DispatchViewState extends ConsumerState<DispatchView> {
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(dispatchProvider);
    final allowedRoles = ref.watch(allowedRolesProvider);

    // Keep the text field in sync when Clear Filters resets searchQuery
    // externally (avoids clobbering the cursor while the user is typing).
    if (_searchController.text != state.searchQuery) {
      _searchController.text = state.searchQuery;
      _searchController.selection = TextSelection.collapsed(
        offset: _searchController.text.length,
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildKpis(state),
          const SizedBox(height: 20),
          _buildActionButtons(),
          const SizedBox(height: 20),
          _buildSearchAndFilters(ref, state, allowedRoles),
          const SizedBox(height: 24),
          const ResponderTable(),
          const SizedBox(height: 24),
          const TeamsSection(),
          const SizedBox(height: 24),
          const VehiclesSection(),
        ],
      ),
    );
  }

  //--------------------------------------------------------------------------
  // KPI CARDS
  //--------------------------------------------------------------------------

  /// Police dispatchers have partner officers (buddy system), so their
  /// responder and partner numbers share one card with a toggle. Other
  /// departments have no partners and keep the plain responder row.
  Widget _buildKpis(DispatchState state) {
    final isPolice = ref.watch(
      currentDispatcherProvider.select(
        (d) => d?.department == EmergencyType.police,
      ),
    );

    return ResponderSummaryCard(
      responders: state.responders,
      showPartnerToggle: isPolice,
    );
  }

  //--------------------------------------------------------------------------
  // ACTION BUTTONS
  //--------------------------------------------------------------------------

  Widget _buildActionButtons() {
    return const DispatchActions();
  }

  //--------------------------------------------------------------------------
  // SEARCH + FILTERS
  //--------------------------------------------------------------------------

  Widget _buildSearchAndFilters(
    WidgetRef ref,
    DispatchState state,
    List<ResponderRole> allowedRoles,
  ) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: panelDecoration(context, radius: 12),
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(
            width: 300,
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Search by code, name or team...',
                prefixIcon: const Icon(Icons.search),
              ),
              onChanged: (value) {
                ref.read(dispatchProvider.notifier).search(value);
              },
            ),
          ),

          GlassDropdown<bool?>(
            value: state.activeOnly,
            hint: 'Status',
            items: const [
              DropdownMenuItem(value: null, child: Text('All')),
              DropdownMenuItem(value: true, child: Text('Active')),
              DropdownMenuItem(value: false, child: Text('Inactive')),
            ],
            onChanged: (value) {
              ref.read(dispatchProvider.notifier).filterByStatus(value);
            },
          ),

          GlassDropdown<ResponderRole?>(
            value: state.selectedRole,
            hint: 'Role',
            items: [
              const DropdownMenuItem(
                value: null,
                child: Text('All Allowed Roles'),
              ),
              ...allowedRoles.map(
                (role) => DropdownMenuItem(
                  value: role,
                  child: Text(role.displayName),
                ),
              ),
            ],
            onChanged: (role) {
              ref.read(dispatchProvider.notifier).filterByRole(role);
            },
          ),

          // Only police have partner officers (buddy system).
          if (ref.watch(
            currentDispatcherProvider.select(
              (d) => d?.department == EmergencyType.police,
            ),
          ))
            GlassDropdown<ResponderAccountFilter?>(
              value: state.accountFilter,
              hint: 'Type',
              items: const [
                DropdownMenuItem(value: null, child: Text('All Types')),
                DropdownMenuItem(
                  value: ResponderAccountFilter.primary,
                  child: Text('Accounts'),
                ),
                DropdownMenuItem(
                  value: ResponderAccountFilter.partner,
                  child: Text('Partner Officers'),
                ),
              ],
              onChanged: (value) {
                ref.read(dispatchProvider.notifier).filterByAccountType(value);
              },
            ),

          OutlinedButton.icon(
            onPressed: () {
              ref.read(dispatchProvider.notifier).clearFilters();
            },
            icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
            label: const Text('Clear Filters'),
          ),
        ],
      ),
    );
  }
}