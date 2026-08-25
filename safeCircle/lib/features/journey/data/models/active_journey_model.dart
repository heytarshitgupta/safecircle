class ActiveJourneyModel {
  final String id;
  final String userId;
  final String circleId;
  final String destinationName;
  final double destinationLat;
  final double destinationLng;
  final DateTime expectedArrivalTime;
  final String status;
  final DateTime createdAt;
  final DateTime? completedAt;

  const ActiveJourneyModel({
    required this.id,
    required this.userId,
    required this.circleId,
    required this.destinationName,
    required this.destinationLat,
    required this.destinationLng,
    required this.expectedArrivalTime,
    required this.status,
    required this.createdAt,
    this.completedAt,
  });

  factory ActiveJourneyModel.fromJson(Map<String, dynamic> json) {
    return ActiveJourneyModel(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      circleId: json['circle_id'] as String,
      destinationName: json['destination_name'] as String,
      destinationLat: (json['destination_lat'] as num).toDouble(),
      destinationLng: (json['destination_lng'] as num).toDouble(),
      expectedArrivalTime: DateTime.parse(json['expected_arrival_time'] as String).toLocal(),
      status: json['status'] as String,
      createdAt: DateTime.parse(json['created_at'] as String).toLocal(),
      completedAt: json['completed_at'] != null
          ? DateTime.parse(json['completed_at'] as String).toLocal()
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'user_id': userId,
      'circle_id': circleId,
      'destination_name': destinationName,
      'destination_lat': destinationLat,
      'destination_lng': destinationLng,
      'expected_arrival_time': expectedArrivalTime.toUtc().toIso8601String(),
      'status': status,
      'created_at': createdAt.toUtc().toIso8601String(),
      if (completedAt != null) 'completed_at': completedAt!.toUtc().toIso8601String(),
    };
  }

  bool get isActive => status == 'active';
  bool get isOverdue => status == 'overdue' || (isActive && DateTime.now().isAfter(expectedArrivalTime));
}
