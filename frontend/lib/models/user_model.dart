class UserModel {
  final String? id;
  final String? email;
  final String? fullName;
  final String? role;
  final String? phone;
  final DateTime? updatedAt;

  const UserModel({
    this.id,
    this.email,
    this.fullName,
    this.role,
    this.phone,
    this.updatedAt,
  });

  factory UserModel.fromJson(
    Map<String, dynamic> json,
  ) {
    return UserModel(
      id: json['id']?.toString(),
      email: json['email']?.toString(),
      fullName: json['fullName']?.toString(),
      role: json['role']?.toString().toUpperCase(),
      phone: json['phone']?.toString(),
      updatedAt: json['updatedAt'] == null
          ? null
          : DateTime.tryParse(json['updatedAt'].toString()),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'email': email,
      'fullName': fullName,
      'role': role,
      'phone': phone,
      if (updatedAt != null) 'updatedAt': updatedAt!.toIso8601String(),
    };
  }
}
