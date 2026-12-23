import '../core/config/app_config.dart';

class ListingModel {
  final String id;
  final String donorOrgName;
  final String donorOrgType;
  final String? donorContactPerson;
  final String? donorPhone;
  final String title;
  final String? description;
  final String category;
  final double quantityKg;
  final DateTime expiryDate;
  final String pickupAddress;
  final double? pickupLatitude;
  final double? pickupLongitude;
  final String pickupWindow;
  final String status;
  final List<String> imageUrls;
  final String? pickupNotes;
  final bool allowPartialClaims;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final int claimCount;

  const ListingModel({
    required this.id,
    required this.donorOrgName,
    required this.donorOrgType,
    this.donorContactPerson,
    this.donorPhone,
    required this.title,
    this.description,
    required this.category,
    required this.quantityKg,
    required this.expiryDate,
    required this.pickupAddress,
    this.pickupLatitude,
    this.pickupLongitude,
    required this.pickupWindow,
    required this.status,
    required this.imageUrls,
    this.pickupNotes,
    required this.allowPartialClaims,
    this.createdAt,
    this.updatedAt,
    required this.claimCount,
  });

  factory ListingModel.fromJson(
      Map<String, dynamic> json,
      ) {
    return ListingModel(
      id: json['id']?.toString() ?? '',

      donorOrgName:
      json['donorOrgName']?.toString() ?? '',

      donorOrgType:
      json['donorOrgType']?.toString() ?? '',

      donorContactPerson:
      _firstNonEmpty(json['donorContactPerson']),

      donorPhone:
      _firstNonEmpty(json['donorPhone']),

      title:
      json['title']?.toString() ?? '',

      description:
      json['description']?.toString(),

      category:
      json['category']?.toString() ?? '',

      quantityKg:
      _toDouble(json['quantityKg']),

      expiryDate:
      DateTime.parse(
        json['expiryDate'].toString(),
      ),

      pickupAddress:
      json['pickupAddress']?.toString() ?? '',

      pickupLatitude:
      _toNullableDouble(
        json['pickupLatitude'],
      ),

      pickupLongitude:
      _toNullableDouble(
        json['pickupLongitude'],
      ),

      pickupWindow:
      json['pickupWindow']?.toString() ?? '',

      status:
      json['status']?.toString() ?? 'AVAILABLE',

      imageUrls:
      _extractImageUrls(
        json['imageUrls'],
      ),

      pickupNotes:
      json['pickupNotes']?.toString(),

      allowPartialClaims:
      json['allowPartialClaims'] == true,

      createdAt:
      json['createdAt'] == null
          ? null
          : DateTime.tryParse(
        json['createdAt'].toString(),
      ),

      updatedAt:
      json['updatedAt'] == null
          ? null
          : DateTime.tryParse(
        json['updatedAt'].toString(),
      ),

      claimCount:
      _toInt(json['claimCount']),
    );
  }

  static double _toDouble(
      dynamic value,
      ) {
    if (value is num) {
      return value.toDouble();
    }

    return double.tryParse(
      value?.toString() ?? '',
    ) ??
        0.0;
  }

  static double? _toNullableDouble(
      dynamic value,
      ) {
    if (value == null) {
      return null;
    }

    if (value is num) {
      return value.toDouble();
    }

    return double.tryParse(
      value.toString(),
    );
  }

  static int _toInt(
      dynamic value,
      ) {
    if (value is int) {
      return value;
    }

    if (value is num) {
      return value.toInt();
    }

    return int.tryParse(
      value?.toString() ?? '',
    ) ??
        0;
  }

  static List<String> _extractImageUrls(
      dynamic value,
      ) {
    if (value is! List) {
      return [];
    }

    final urls = <String>[];
    final seen = <String>{};

    for (final item in value) {
      String? reference;

      if (item is String) {
        reference = item;
      } else if (item is Map) {
        reference =
            _firstNonEmpty(item['url']) ??
                _firstNonEmpty(item['presignedUrl']);

        if (reference == null) {
          final objectKey =
          _firstNonEmpty(item['objectKey']);

          if (objectKey != null) {
            reference = AppConfig
                .imageUrlForObjectKey(objectKey);
          }
        }
      }

      if (reference == null) {
        continue;
      }

      final url =
      AppConfig.resolveMediaUrl(reference);

      if (url.isEmpty || !seen.add(url)) {
        continue;
      }

      urls.add(url);
    }

    return urls;
  }

  static String? _firstNonEmpty(dynamic value) {
    final text = value?.toString().trim();

    if (text == null || text.isEmpty) {
      return null;
    }

    return text;
  }
}