import '../../../../shared/models/user_profile.dart';

class MemberLocationModel {
  final String userId;
  final String circleId;
  final double latitude;
  final double longitude;
  final double heading;
  final double speed;
  final int batteryLevel;
  final bool isCharging;
  final DateTime updatedAt;
  
  final UserProfile? profile
  ; // Enriched with profile data

  const MemberLocationModel({
    required this.userId,
    required this.circleId,
    required this.latitude,
    required this.longitude,
    required this.heading,
    
    required this.speed,
    required this.batteryLevel,
    required this.isCharging,
    required this.updatedAt,
    this.profile,
  });

  factory MemberLocationModel.fromJson(Map<String, dynamic> json) {
    return MemberLocationModel(
      userId: json['user_id'] as String,
      circleId: json['circle_id'] as String,
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      heading: (json['heading'] as num?)?.toDouble() ?? 0.0,
      speed: (json['speed'] as num?)?.toDouble() ?? 0.0,
      batteryLevel: json['battery_level'] as int? ?? 100,
      isCharging: json['is_charging'] as bool? ?? false,
      updatedAt: DateTime.parse(json['updated_at'] as String).toLocal(),
      profile: json['profiles'] != null 
          ? UserProfile.fromJson(json['profiles']) 
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'user_id': userId,
      'circle_id': circleId,
      'latitude': latitude,
      'longitude': longitude,
      'heading': heading,
      'speed': speed,
      'battery_level': batteryLevel,
      'is_charging': isCharging,
      'updated_at': updatedAt.toUtc().toIso8601String(),
    };
  }

  MemberLocationModel copyWith({
    String? userId,
    String? circleId,
    double? latitude,
    double? longitude,
    double? heading,
    double? speed,
    int? batteryLevel,
    bool? isCharging,
    DateTime? updatedAt,
    UserProfile? profile,
  }) {
    return MemberLocationModel(
      userId: userId ?? this.userId,
      circleId: circleId ?? this.circleId,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      heading: heading ?? this.heading,
      speed: speed ?? this.speed,
      batteryLevel: batteryLevel ?? this.batteryLevel,
      isCharging: isCharging ?? this.isCharging,
      updatedAt: updatedAt ?? this.updatedAt,
      profile: profile ?? this.profile,
    );
  }
}
