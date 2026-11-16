// import '../models/responder_model.dart';
// import 'dispatch_repository.dart';

// class LocalDispatchRepository
//     implements DispatchRepository {

//   final List<ResponderModel> _responders = [];

//   @override
//   Future<List<ResponderModel>> getResponders() async {
//     return List.from(_responders);
//   }

//   @override
//   Future<void> addResponder(
//     ResponderModel responder,
//   ) async {
//     _responders.add(responder);
//   }

//   @override
//   Future<void> updateResponder(
//     ResponderModel responder,
//   ) async {
//     final index = _responders.indexWhere(
//       (r) => r.id == responder.id,
//     );

//     if (index != -1) {
//       _responders[index] = responder;
//     }
//   }

//   @override
//   Future<void> deactivateResponder(
//     String responderId,
//   ) async {
//     final index = _responders.indexWhere(
//       (r) => r.id == responderId,
//     );

//     if (index != -1) {
//       _responders[index] = _responders[index].copyWith(
//         isActive: false,
//       );
//     }
//   }

//   @override
//   Future<void> activateResponder(String id) async {
//     final index = _responders.indexWhere((r) => r.id == id);

//     if (index == -1) return;

//     _responders[index] = _responders[index].copyWith(
//       isActive: true,
//     );
//   }
// }