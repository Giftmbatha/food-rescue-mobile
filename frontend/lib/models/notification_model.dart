class NotificationModel {
  final String? id;
  final String? type;
  final String title;
  final String body;
  final bool isRead;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const NotificationModel({
    this.id,
    this.type,
    required this.title,
    required this.body,
    required this.isRead,
    this.createdAt,
    this.updatedAt,
  });

  factory NotificationModel.fromJson(
    Map<String, dynamic> json,
  ) {
    return NotificationModel(
      id: json['id']?.toString(),
      type: json['type']?.toString(),
      title: json['title']?.toString() ?? '',
      body: json['body']?.toString() ??
          json['message']?.toString() ??
          '',
      isRead: json['isRead'] == true,
      createdAt:
          DateTime.tryParse(
            json['createdAt']?.toString() ?? '',
          ),
      updatedAt:
          DateTime.tryParse(
            json['updatedAt']?.toString() ?? '',
          ),
    );
  }

  NotificationModel copyWith({
    bool? isRead,
  }) {
    return NotificationModel(
      id: id,
      type: type,
      title: title,
      body: body,
      isRead: isRead ?? this.isRead,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }
}
