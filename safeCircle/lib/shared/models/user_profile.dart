class UserProfile {
  final String id;
  final String fullName;
  final String email;
  final String? phoneNumber;
  final bool isSafe;
  final String? role;

  const UserProfile({
    required this.id,
    required this.fullName,
    required this.email,
    this.phoneNumber,
    this.isSafe = true,
    this.role,
  });

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      id: json['id'] as String,
      fullName: json['full_name'] as String? ?? 'User',
      email: json['email'] as String? ?? '',
      phoneNumber: json['phone_number'] as String?,
      isSafe: json['is_safe'] as bool? ?? true,
      role: json['role'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'full_name': fullName,
      'email': email,
      'phone_number': phoneNumber,
      'is_safe': isSafe,
      if (role != null) 'role': role,
    };
  }
}
