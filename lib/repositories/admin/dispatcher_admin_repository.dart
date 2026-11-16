import '/models/admin/delete_dispatcher_result.dart';
import '/models/admin/dispatcher_account_model.dart';

abstract class DispatcherAdminRepository {
  /// Live list of every dispatcher in every department.
  Stream<List<DispatcherAccount>> watchDispatchers();

  /// Calls the `createDispatcher` Cloud Function. Throws
  /// FirebaseFunctionsException unchanged so the ViewModel can read `.code`.
  Future<CreateDispatcherResult> createDispatcher(NewDispatcherInput input);

  /// Calls the `deleteDispatcher` Cloud Function, which checks the agency
  /// still has another dispatcher and deletes inside one transaction. Throws
  /// FirebaseFunctionsException unchanged: `failed-precondition` means the
  /// target is the agency's last dispatcher.
  Future<DeleteDispatcherResult> deleteDispatcher(String uid);
}