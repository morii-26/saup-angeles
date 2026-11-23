import 'package:cloud_firestore/cloud_firestore.dart';

import '/enum/emergency_type.dart';

/// A document of the `emergencyServices` collection.
class EmergencyServiceModel {
  /// Firestore document ID (the Station ID), typed by the Super Admin when
  /// the service is created (e.g. ACPO-04, BFP-01) and immutable afterwards:
  /// dispatcher accounts reference it.
  final String id;
  final String name;
  final EmergencyType type;
  final String address;
  final String contactNumber;
  final bool isActive;

  /// Null only for legacy documents saved without a location.
  final GeoPoint? location;

  /// The Google Places ID, set when the station was imported or linked with
  /// the Discover Stations tool. Read-only here: [toMap] never writes it, so
  /// saving the edit form cannot erase it.
  final String? placeId;

  const EmergencyServiceModel({
    this.id = '',
    required this.name,
    required this.type,
    required this.address,
    required this.contactNumber,
    required this.isActive,
    required this.location,
    this.placeId,
  });

  /// Returns null when `type` is missing or unknown so one bad document
  /// can't break the whole list.
  static EmergencyServiceModel? tryFromMap(
    Map<String, dynamic> map,
    String documentId,
  ) {
    final matches = EmergencyType.values.where((t) => t.name == map['type']);

    if (matches.isEmpty) return null;

    final location = map['location'];

    return EmergencyServiceModel(
      id: documentId,
      name: (map['name'] as String?) ?? '',
      type: matches.first,
      address: (map['address'] as String?) ?? '',
      contactNumber: (map['contactNumber'] as String?) ?? '',
      isActive: map['isActive'] as bool? ?? true,
      location: location is GeoPoint ? location : null,
      placeId: map['placeId'] is String && (map['placeId'] as String).isNotEmpty
          ? map['placeId'] as String
          : null,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'type': type.name,
      'address': address,
      'contactNumber': contactNumber,
      'isActive': isActive,
      'location': location,
    };
  }
}
