class ClaimModel {
  final String? id;
  final String? listingId;
  final String? listingTitle;
  final String? ngoId;
  final String? ngoOrgName;
  final String status;
  final DateTime? proposedPickupTime;
  final String? message;
  final String? donorResponse;
  final DateTime? completedAt;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  // Donor
  final String? donorId;
  final String? donorOrgName;
  final String? donorOrgType;

  // Listing
  final String? category;
  final double? quantityKg;
  final DateTime? expiryDate;
  final String? pickupAddress;
  final double? pickupLatitude;
  final double? pickupLongitude;
  final String? pickupWindow;
  final String? pickupNotes;
  final bool? allowPartialClaims;

  // Post-pickup rating by the signed-in participant
  final bool canRate;
  final int? myRatingScore;
  final String? myRatingComment;

  const ClaimModel({
    this.id,
    this.listingId,
    this.listingTitle,
    this.ngoId,
    this.ngoOrgName,
    this.status = 'PENDING',
    this.proposedPickupTime,
    this.message,
    this.donorResponse,
    this.completedAt,
    this.createdAt,
    this.updatedAt,

    this.donorId,
    this.donorOrgName,
    this.donorOrgType,

    this.category,
    this.quantityKg,
    this.expiryDate,
    this.pickupAddress,
    this.pickupLatitude,
    this.pickupLongitude,
    this.pickupWindow,
    this.pickupNotes,
    this.allowPartialClaims,

    this.canRate = false,
    this.myRatingScore,
    this.myRatingComment,
  });

  factory ClaimModel.fromJson(
      Map<String, dynamic> json,
      ) {
    return ClaimModel(
      id: json['id']?.toString(),
      listingId: json['listingId']?.toString(),
      listingTitle: json['listingTitle']?.toString(),

      ngoId: json['ngoId']?.toString(),
      ngoOrgName: json['ngoOrgName']?.toString(),

      status: json['status']?.toString() ?? 'PENDING',

      proposedPickupTime:
      _dateTime(json['proposedPickupTime']),

      message: json['message']?.toString(),

      donorResponse:
      json['donorResponse']?.toString(),

      completedAt:
      _dateTime(json['completedAt']),

      createdAt:
      _dateTime(json['createdAt']),

      updatedAt:
      _dateTime(json['updatedAt']),

      // Donor
      donorId:
      json['donorId']?.toString(),

      donorOrgName:
      json['donorOrgName']?.toString(),

      donorOrgType:
      json['donorOrgType']?.toString(),

      // Listing
      category:
      json['category']?.toString(),

      quantityKg:
      _toDouble(json['quantityKg']),

      expiryDate:
      _dateTime(json['expiryDate']),

      pickupAddress:
      json['pickupAddress']?.toString(),

      pickupLatitude:
      _toDouble(json['pickupLatitude']),

      pickupLongitude:
      _toDouble(json['pickupLongitude']),

      pickupWindow:
      json['pickupWindow']?.toString(),

      pickupNotes:
      json['pickupNotes']?.toString(),

      allowPartialClaims:
      json['allowPartialClaims'] as bool?,

      canRate:
      json['canRate'] as bool? ?? false,

      myRatingScore:
      _toInt(json['myRatingScore']),

      myRatingComment:
      json['myRatingComment']?.toString(),
    );
  }

  static DateTime? _dateTime(dynamic value) {
    if (value == null) {
      return null;
    }

    return DateTime.tryParse(
      value.toString(),
    );
  }

  static double? _toDouble(dynamic value) {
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

  static int? _toInt(dynamic value) {
    if (value == null) {
      return null;
    }

    if (value is num) {
      return value.toInt();
    }

    return int.tryParse(
      value.toString(),
    );
  }
}