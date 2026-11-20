import 'package:flutter/material.dart';

import 'responder_form.dart';

/// "Create Responder". Every department, police included, creates exactly one
/// kind of responder: a full account with login credentials.
///
/// Non-loginable accounts and Partner Officers can no longer be created from
/// here (historical ones stay readable and editable elsewhere).
class CreateResponderDialog extends StatelessWidget {
  const CreateResponderDialog({super.key});

  @override
  Widget build(BuildContext context) => const ResponderForm();
}
