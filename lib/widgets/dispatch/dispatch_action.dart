import 'package:flutter/material.dart';

import 'create_responder_dialog.dart';
import '/widgets/common/app_dialog.dart';

class DispatchActions extends StatelessWidget {
  const DispatchActions({super.key});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [

        // CREATE
        ElevatedButton.icon(
          onPressed: () {
            showAppDialog(
              context: context,
              builder: (_) => const CreateResponderDialog(),
            );
          },
          icon: const Icon(Icons.person_add_alt_1),
          label: const Text('Create Responder'),
        ),
      ],
    );
  }
}