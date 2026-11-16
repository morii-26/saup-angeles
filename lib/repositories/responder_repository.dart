import '/models/responder_model.dart';

abstract class ResponderRepository {
  /// Live view of one `responders/{id}` document (name, role, contact
  /// number, agency). Emits null while the document does not exist or
  /// cannot be parsed.
  Stream<ResponderModel?> watchResponder(String id);
}
