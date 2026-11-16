import 'package:flutter/material.dart';

import '/models/responder_model.dart';
import 'partner_officer_form.dart';
import 'responder_form.dart';

class EditResponderDialog extends StatelessWidget {
  final ResponderModel responder;

  const EditResponderDialog({
    super.key,
    required this.responder,
  });

  @override
  Widget build(BuildContext context) {
    // A partner has no account, so it has its own (smaller) form. Each form
    // draws its own dialog frame (header, close X, buttons).
    return responder.isPartner
        ? PartnerOfficerForm(partner: responder)
        : ResponderForm(responder: responder);
  }
}
