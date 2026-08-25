class SosEventModel {
  final String id;
  final String userId;
  final String circleId;
  final String activationSource;
  final DateTime createdAt;
  final double? latitude;
  final double? longitude;
  final int? batteryLevel;
  final DateTime? resolvedAt;
  final String? resolvedBy;

  SosEventModel({
    required this.id,
    required this.userId,
    required this.circleId,
    required this.activationSource,
    required this.createdAt,
    this.latitude,
    this.longitude,
    this.batteryLevel,
    this.resolvedAt,
    this.resolvedBy,
  });

  factory SosEventModel.fromJson(Map<String, dynamic> json) {
    return SosEventModel(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      circleId: json['circle_id'] as String,
      activationSource: json['activation_source'] as String,
      createdAt: DateTime.parse(json['created_at'] as String),
      latitude: json['latitude'] as double?,
      longitude: json['longitude'] as double?,
      batteryLevel: json['battery_level'] as int?,
      resolvedAt: json['resolved_at'] != null ? DateTime.parse(json['resolved_at'] as String) : null,
      resolvedBy: json['resolved_by'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'user_id': userId,
      'circle_id': circleId,
      'activation_source': activationSource,
      'created_at': createdAt.toUtc().toIso8601String(),
      if (latitude != null) 'latitude': latitude,
      if (longitude != null) 'longitude': longitude,
      if (batteryLevel != null) 'battery_level': batteryLevel,
      if (resolvedAt != null) 'resolved_at': resolvedAt!.toUtc().toIso8601String(),
      if (resolvedBy != null) 'resolved_by': resolvedBy,
    };
  }

  String get formattedActivationSource {
    switch (activationSource) {
      case 'lock_screen':
        return 'SOS pressed from Lock Screen';
      case 'home_widget':
        return 'SOS pressed from Home Screen Widget';
      case 'app':
      default:
        return 'SOS pressed from App';
    }
  }
}
