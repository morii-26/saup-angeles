import 'package:flutter/material.dart';

import '/enum/responder_availability.dart';
import '/models/responder_model.dart';
import '/utils/app_colors.dart';
import '/widgets/common/dashboard_stat_card.dart';

/// One summary card for the Responder Management tab (police dispatchers).
///
/// It opens on the Responder Summary. A small button in the header flips it
/// to the Partner Officer Summary and back, so both sets of numbers share one
/// card instead of taking two. Which side is showing is plain local state: it
/// is a view preference, not data other screens care about.
class ResponderSummaryCard extends StatefulWidget {
  /// Every responder-collection document for the signed-in dispatcher's
  /// station, login accounts and partner officers together.
  final List<ResponderModel> responders;

  /// False for departments without a buddy system: the card (and its toggle)
  /// is dropped and only the plain responder row is shown.
  final bool showPartnerToggle;

  const ResponderSummaryCard({
    super.key,
    required this.responders,
    this.showPartnerToggle = true,
  });

  @override
  State<ResponderSummaryCard> createState() => _ResponderSummaryCardState();
}

class _ResponderSummaryCardState extends State<ResponderSummaryCard> {
  bool _showPartners = false;

  @override
  Widget build(BuildContext context) {
    if (!widget.showPartnerToggle) return _responderCards(widget.responders);

    final title = _showPartners ? 'Partner Officer Summary' : 'Responder Summary';
    final toggleLabel = _showPartners ? 'Show Responders' : 'Show Partner Officers';

    return DashboardSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AppColors.text1,
                    ),
                  ),
                ),
                Tooltip(
                  message: toggleLabel,
                  child: TextButton.icon(
                    onPressed: () =>
                        setState(() => _showPartners = !_showPartners),
                    icon: const Icon(Icons.swap_horiz, size: 16),
                    label: Text(toggleLabel),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.text2,
                      visualDensity: VisualDensity.compact,
                      textStyle: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.border),
          Padding(
            padding: const EdgeInsets.all(16),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              // Align to the top so the two views never jump vertically.
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.topCenter,
                children: [...previous, if (current != null) current],
              ),
              child: KeyedSubtree(
                key: ValueKey(_showPartners),
                child: _showPartners
                    ? _partnerCards(widget.responders)
                    : _responderCards(widget.responders),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _responderCards(List<ResponderModel> all) {
    final accounts = all.where((r) => !r.isPartner).toList();

    // The three availability states (ResponderModel.availability) cover every
    // account exactly once, so On Duty + On Incident + Off Duty = Responders.
    int count(ResponderAvailability a) =>
        accounts.where((r) => r.availability == a).length;

    final onDuty = count(ResponderAvailability.onDuty);
    final onIncident = count(ResponderAvailability.onIncident);
    final offDuty = count(ResponderAvailability.offDuty);
    // Already inside Off Duty; shown separately because they need activating.
    final inactive = accounts.where((r) => !r.isActive).length;

    return DashboardStatRow(
      cards: [
        DashboardStatCard(
          icon: Icons.groups_outlined,
          iconBg: AppColors.rowHover,
          iconColor: AppColors.slateLight,
          value: '${accounts.length}',
          label: 'Responders',
          note: 'Accounts with login',
        ),
        DashboardStatCard(
          icon: Icons.check_circle_outline,
          iconBg: AppColors.successBg,
          iconColor: AppColors.success,
          value: '$onDuty',
          label: 'On Duty',
          note: 'Clocked in, ready to dispatch',
        ),
        DashboardStatCard(
          icon: Icons.local_shipping_outlined,
          iconBg: AppColors.activeBg,
          iconColor: AppColors.active,
          value: '$onIncident',
          label: 'On Incident',
          note: 'Assigned to an active call',
        ),
        DashboardStatCard(
          icon: Icons.pause_circle_outline,
          iconBg: AppColors.rowHover,
          iconColor: AppColors.slateLight,
          value: '$offDuty',
          label: 'Off Duty',
          note: 'Not clocked in, or deactivated',
        ),
        DashboardStatCard(
          icon: Icons.person_off_outlined,
          iconBg: AppColors.urgentBg,
          iconColor: AppColors.urgent,
          value: '$inactive',
          label: 'Inactive',
          note: 'Deactivated (counted in Off Duty)',
        ),
      ],
    );
  }

  /// Partner officers have no login and are never dispatched on their own, so
  /// availability and duty do not apply: only how many exist and whether each
  /// profile is switched on.
  Widget _partnerCards(List<ResponderModel> all) {
    final partners = all.where((r) => r.isPartner).toList();
    final active = partners.where((r) => r.isActive).length;
    final inactive = partners.length - active;

    return DashboardStatRow(
      cards: [
        DashboardStatCard(
          icon: Icons.people_outline,
          iconBg: AppColors.rowHover,
          iconColor: AppColors.slateLight,
          value: '${partners.length}',
          label: 'Partner Officers',
          note: 'No login, buddy pairing only',
        ),
        DashboardStatCard(
          icon: Icons.check_circle_outline,
          iconBg: AppColors.successBg,
          iconColor: AppColors.success,
          value: '$active',
          label: 'Active',
          note: 'Profiles switched on',
        ),
        DashboardStatCard(
          icon: Icons.person_off_outlined,
          iconBg: AppColors.urgentBg,
          iconColor: AppColors.urgent,
          value: '$inactive',
          label: 'Inactive',
          note: 'Deactivated profiles',
        ),
      ],
    );
  }
}
