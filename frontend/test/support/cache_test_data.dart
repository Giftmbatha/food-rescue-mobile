import 'package:food_rescue_mobile/models/sync_snapshot_model.dart';

/// Shared payload builders for offline-cache tests. Field names mirror the
/// backend DTOs (camelCase JSON).
Map<String, dynamic> listingJson({
  String id = 'listing-1',
  String title = 'Fresh Bread',
  String category = 'BAKERY',
  String status = 'AVAILABLE',
  double quantityKg = 10,
  double? pickupLatitude = -26.2041,
  double? pickupLongitude = 28.0473,
  String createdAt = '2026-12-20T10:00:00',
  String? updatedAt = '2026-12-20T10:05:00',
  String expiryDate = '2026-12-30T18:00:00',
  List<String> imageUrls = const [],
  String donorOrgName = 'Local Bakery',
}) {
  return <String, dynamic>{
    'id': id,
    'donorOrgName': donorOrgName,
    'donorOrgType': 'BAKERY',
    'title': title,
    'description': 'Description for $title',
    'category': category,
    'quantityKg': quantityKg,
    'expiryDate': expiryDate,
    'pickupAddress': '12 Main Road, Johannesburg',
    'pickupLatitude': pickupLatitude,
    'pickupLongitude': pickupLongitude,
    'pickupWindow': '14:00 - 16:00',
    'status': status,
    'imageUrls': imageUrls,
    'allowPartialClaims': false,
    'createdAt': createdAt,
    if (updatedAt != null) 'updatedAt': updatedAt,
    'claimCount': 0,
  };
}

Map<String, dynamic> claimJson({
  String id = 'claim-1',
  String listingId = 'listing-1',
  String listingTitle = 'Fresh Bread',
  String status = 'PENDING',
  String createdAt = '2026-12-21T09:00:00',
  String? updatedAt = '2026-12-21T09:05:00',
}) {
  return <String, dynamic>{
    'id': id,
    'listingId': listingId,
    'listingTitle': listingTitle,
    'ngoId': 'ngo-1',
    'ngoOrgName': 'Hope Kitchen',
    'status': status,
    'proposedPickupTime': '2026-12-22T14:00:00',
    'message': 'We can collect at 2pm.',
    'createdAt': createdAt,
    if (updatedAt != null) 'updatedAt': updatedAt,
    'category': 'BAKERY',
    'quantityKg': 10,
    'pickupAddress': '12 Main Road, Johannesburg',
    'pickupLatitude': -26.2041,
    'pickupLongitude': 28.0473,
    'pickupWindow': '14:00 - 16:00',
    'allowPartialClaims': false,
    'canRate': false,
  };
}

Map<String, dynamic> notificationJson({
  String id = 'note-1',
  String title = 'New claim',
  String body = 'An NGO wants your bread.',
  bool isRead = false,
  String createdAt = '2026-12-21T09:00:00',
  String? updatedAt = '2026-12-21T09:00:00',
}) {
  return <String, dynamic>{
    'id': id,
    'type': 'CLAIM_RECEIVED',
    'title': title,
    'body': body,
    'isRead': isRead,
    'createdAt': createdAt,
    if (updatedAt != null) 'updatedAt': updatedAt,
  };
}

Map<String, dynamic> donorProfileJson() {
  return <String, dynamic>{
    'id': 'donor-1',
    'userId': 'user-1',
    'orgName': 'Local Bakery',
    'orgType': 'BAKERY',
    'address': '12 Main Road, Johannesburg',
    'contactPerson': 'Thandi',
    'phone': '+27 82 000 0000',
    'latitude': -26.2041,
    'longitude': 28.0473,
    'ratingAvg': 4.5,
    'updatedAt': '2026-12-20T10:05:00',
  };
}

Map<String, dynamic> donorStatsJson() {
  return <String, dynamic>{
    'donorId': 'donor-1',
    'orgName': 'Local Bakery',
    'totalListings': 12,
    'activeListings': 3,
    'completedClaims': 8,
    'totalKgDonated': 120.5,
    'averageRating': 4.5,
    'ratingCount': 6,
  };
}

Map<String, dynamic> ngoProfileJson() {
  return <String, dynamic>{
    'id': 'ngo-1',
    'userId': 'user-2',
    'orgName': 'Hope Kitchen',
    'regNumber': 'NGO-123',
    'address': '5 Church Street, Johannesburg',
    'phone': '+27 11 000 0000',
    'contactPerson': 'Sipho',
    'serviceArea': 'Johannesburg',
    'latitude': -26.205,
    'longitude': 28.048,
    'updatedAt': '2026-12-20T11:05:00',
  };
}

Map<String, dynamic> ngoStatsJson() {
  return <String, dynamic>{
    'ngoId': 'ngo-1',
    'orgName': 'Hope Kitchen',
    'totalClaims': 9,
    'pendingClaims': 1,
    'approvedClaims': 2,
    'completedPickups': 6,
    'totalKgReceived': 85.0,
    'averageRating': 4.8,
    'ratingCount': 5,
  };
}

Map<String, dynamic> userJson() {
  return <String, dynamic>{
    'id': 'user-1',
    'email': 'donor@example.com',
    'fullName': 'Thandi Mokoena',
    'role': 'DONOR',
    'phone': '+27 82 000 0000',
    'updatedAt': '2026-12-20T10:05:00',
  };
}

Map<String, dynamic> snapshotJson({
  int version = 1,
  String generatedAt = '2026-12-23T08:00:00',
  List<Map<String, dynamic>>? availableListings,
  List<Map<String, dynamic>>? myListings,
  List<Map<String, dynamic>>? nearbyListings,
  List<Map<String, dynamic>>? claims,
  List<Map<String, dynamic>>? notifications,
  int unreadNotificationCount = 1,
  bool includeNearby = true,
  bool includeProfiles = true,
}) {
  return <String, dynamic>{
    'version': version,
    'generatedAt': generatedAt,
    'user': userJson(),
    if (includeProfiles) ...{
      'donorProfile': donorProfileJson(),
      'donorStats': donorStatsJson(),
      'ngoProfile': ngoProfileJson(),
      'ngoStats': ngoStatsJson(),
    },
    'availableListings': availableListings ?? [listingJson()],
    'myListings': myListings ?? [listingJson(id: 'mine-1', title: 'My Bread')],
    if (includeNearby)
      'nearbyListings': nearbyListings ?? [listingJson()],
    'claims': claims ?? [claimJson()],
    'notifications':
        notifications ?? [notificationJson()],
    'unreadNotificationCount': unreadNotificationCount,
  };
}

SyncSnapshotModel snapshotModel({
  Map<String, dynamic>? json,
}) {
  return SyncSnapshotModel.fromJson(json ?? snapshotJson());
}
