import '/models/user_model.dart';

abstract class DispatcherRepository {
  Future<UserModel?> getCurrentDispatcher();
}