import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/emergency_type.dart';
import '/providers/auth_provider.dart';
import 'partner_officer_form.dart';
import 'responder_form.dart';

enum _CreateMode { primary, partner }

/// "Create Responder". Police dispatchers first choose what they are
/// creating:
///  - Primary Responder: a full account with login credentials (the existing
///    flow), or
///  - Partner Officer: a non-login profile used only for buddy pairing.
/// Other departments have no buddy system, so they go straight to the
/// account form.
class CreateResponderDialog extends ConsumerStatefulWidget {
  const CreateResponderDialog({super.key});

  @override
  ConsumerState<CreateResponderDialog> createState() =>
      _CreateResponderDialogState();
}

class _CreateResponderDialogState extends ConsumerState<CreateResponderDialog> {
  _CreateMode _mode = _CreateMode.primary;

  @override
  Widget build(BuildContext context) {
    final isPolice = ref.watch(
      currentDispatcherProvider.select(
        (d) => d?.department == EmergencyType.police,
      ),
    );

    // Never show the partner form to a non-police dispatcher.
    final mode = isPolice ? _mode : _CreateMode.primary;

    final selector = isPolice
        ? SizedBox(
            width: double.infinity,
            child: SegmentedButton<_CreateMode>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: _CreateMode.primary,
                  icon: Icon(Icons.verified_user_outlined),
                  label: Text('Responder With a Login'),
                ),
                ButtonSegment(
                  value: _CreateMode.partner,
                  icon: Icon(Icons.people_outline),
                  label: Text('Partner Officer (No Login)'),
                ),
              ],
              selected: {mode},
              onSelectionChanged: (selection) =>
                  setState(() => _mode = selection.first),
            ),
          )
        : null;

    // Keyed so switching modes starts a clean form. Each form draws its own
    // dialog frame (header, close X, buttons).
    if (mode == _CreateMode.partner) {
      return PartnerOfficerForm(
        key: const ValueKey('partner'),
        modeSelector: selector,
      );
    }

    return ResponderForm(
      key: const ValueKey('primary'),
      modeSelector: selector,
    );
  }
}
