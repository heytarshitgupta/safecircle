class EvidenceItem {
  final String id;
  final String filePath;
  final String type; // 'audio' | 'video' | 'both'
  final String timestamp;
  final int durationSeconds;
  final int fileSizeBytes;
  final String userId;

  EvidenceItem({
    required this.id,
    required this.filePath,
    required this.type,
    required this.timestamp,
    required this.durationSeconds,
    required this.fileSizeBytes,
    required this.userId,
  });

  factory EvidenceItem.fromJson(Map<String, dynamic> json) {
    return EvidenceItem(
      id: json['id'] as String? ?? '',
      filePath: json['file_path'] as String? ?? '',
      type: json['type'] as String? ?? 'both',
      timestamp: json['timestamp'] as String? ?? '',
      durationSeconds: json['duration_seconds'] as int? ?? 0,
      fileSizeBytes: json['file_size_bytes'] as int? ?? 0,
      userId: json['user_id'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'file_path': filePath,
        'type': type,
        'timestamp': timestamp,
        'duration_seconds': durationSeconds,
        'file_size_bytes': fileSizeBytes,
        'user_id': userId,
      };

  String get formattedSize {
    if (fileSizeBytes < 1024) {
      return '$fileSizeBytes B';
    } else if (fileSizeBytes < 1024 * 1024) {
      return '${(fileSizeBytes / 1024).toStringAsFixed(1)} KB';
    } else {
      return '${(fileSizeBytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
  }

  String get formattedDuration {
    final mins = durationSeconds ~/ 60;
    final secs = durationSeconds % 60;
    return '${mins.toString().padLeft(1, '0')}:${secs.toString().padLeft(2, '0')}';
  }
}
