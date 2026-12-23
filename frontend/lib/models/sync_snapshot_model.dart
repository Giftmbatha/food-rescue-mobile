import 'claim_model.dart';
import 'donor_model.dart';
import 'donor_stats_model.dart';
import 'listing_model.dart';
import 'ngo_model.dart';
import 'ngo_stats_model.dart';
import 'notification_model.dart';
import 'user_model.dart';

/// Full offline state returned by `GET /api/v1/sync/snapshot`.
///
/// [rawJson] is kept alongside the typed models so [LocalCache] can persist
/// the exact server payload (including fields newer clients may add).
class SyncSnapshotModel {
  final int version;
  final DateTime? generatedAt;
  final UserModel? user;
  final DonorModel? donorProfile;
  final DonorStatsModel? donorStats;
  final NgoModel? ngoProfile;
  final NgoStatsModel? ngoStats;
  final List<ListingModel> availableListings;
  final List<ListingModel> myListings;
  final List<ClaimModel> claims;
  final List<NotificationModel> notifications;
  final int unreadNotificationCount;
  final List<ListingModel> nearbyListings;
  final Map<String, dynamic> rawJson;

  const SyncSnapshotModel({
    required this.version,
    this.generatedAt,
    this.user,
    this.donorProfile,
    this.donorStats,
    this.ngoProfile,
    this.ngoStats,
    required this.availableListings,
    required this.myListings,
    required this.claims,
    required this.notifications,
    required this.unreadNotificationCount,
    required this.nearbyListings,
    required this.rawJson,
  });

  factory SyncSnapshotModel.fromJson(Map<String, dynamic> json) {
    final userJson = _asMap(json['user']);
    final donorProfileJson = _asMap(json['donorProfile']);
    final donorStatsJson = _asMap(json['donorStats']);
    final ngoProfileJson = _asMap(json['ngoProfile']);
    final ngoStatsJson = _asMap(json['ngoStats']);

    return SyncSnapshotModel(
      version: _toInt(json['version']) ?? 1,
      generatedAt: _toDate(json['generatedAt']),
      user: userJson == null ? null : UserModel.fromJson(userJson),
      donorProfile:
          donorProfileJson == null ? null : DonorModel.fromJson(donorProfileJson),
      donorStats:
          donorStatsJson == null ? null : DonorStatsModel.fromJson(donorStatsJson),
      ngoProfile:
          ngoProfileJson == null ? null : NgoModel.fromJson(ngoProfileJson),
      ngoStats: ngoStatsJson == null ? null : NgoStatsModel.fromJson(ngoStatsJson),
      availableListings: _asMapList(json['availableListings'])
          .map(ListingModel.fromJson)
          .toList(growable: false),
      myListings: _asMapList(json['myListings'])
          .map(ListingModel.fromJson)
          .toList(growable: false),
      claims: _asMapList(json['claims'])
          .map(ClaimModel.fromJson)
          .toList(growable: false),
      notifications: _asMapList(json['notifications'])
          .map(NotificationModel.fromJson)
          .toList(growable: false),
      unreadNotificationCount: _toInt(json['unreadNotificationCount']) ?? 0,
      nearbyListings: _asMapList(json['nearbyListings'])
          .map(ListingModel.fromJson)
          .toList(growable: false),
      rawJson: json,
    );
  }

  /// Whether the server included a nearby list (i.e. coordinates were sent).
  bool get includesNearby => rawJson['nearbyListings'] is List;

  static Map<String, dynamic>? _asMap(dynamic value) {
    if (value is Map<String, dynamic>) {
      return value;
    }

    if (value is Map) {
      return value.map(
        (key, item) => MapEntry(key.toString(), item),
      );
    }

    return null;
  }

  static List<Map<String, dynamic>> _asMapList(dynamic value) {
    if (value is! List) {
      return const [];
    }

    final result = <Map<String, dynamic>>[];

    for (final item in value) {
      final map = _asMap(item);

      if (map != null) {
        result.add(map);
      }
    }

    return result;
  }

  static DateTime? _toDate(dynamic value) {
    if (value == null) {
      return null;
    }

    return DateTime.tryParse(value.toString());
  }

  static int? _toInt(dynamic value) {
    if (value is int) {
      return value;
    }

    if (value is num) {
      return value.toInt();
    }

    return int.tryParse(value?.toString() ?? '');
  }
}
