class UserProfile {
  final String userId;
  final String name;
  final String email;
  final int points;
  final String? photoUrl;
  final DateTime? createdAt;

  const UserProfile({
    required this.userId,
    required this.name,
    required this.email,
    required this.points,
    this.photoUrl,
    this.createdAt,
  });

  factory UserProfile.fromJson(Map<String, dynamic> data) {
    return UserProfile(
      userId: (data['id'] ?? data['userId'] ?? '').toString(),
      name: (data['display_name'] ?? data['name'] ?? 'Anonymous').toString(),
      email: (data['email'] ?? 'No Email').toString(),
      points: (data['points'] as num?)?.toInt() ?? 0,
      photoUrl: (data['avatar_url'] ?? data['photoUrl'])?.toString(),
      createdAt: data['created_at'] != null
          ? DateTime.tryParse(data['created_at'].toString())
          : null,
    );
  }

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  UserProfile copyWith({
    String? name,
    String? email,
    int? points,
    String? photoUrl,
    DateTime? createdAt,
  }) {
    return UserProfile(
      userId: userId,
      name: name ?? this.name,
      email: email ?? this.email,
      points: points ?? this.points,
      photoUrl: photoUrl ?? this.photoUrl,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}

class UserStats {
  final int rank;
  final int totalUsers;
  final int points;
  final int contributionCount;

  const UserStats({
    required this.rank,
    required this.totalUsers,
    required this.points,
    required this.contributionCount,
  });

  factory UserStats.fromJson(Map<String, dynamic> json) {
    return UserStats(
      rank: (json['rank'] as num?)?.toInt() ?? 0,
      totalUsers: (json['total_users'] as num?)?.toInt() ?? 0,
      points: (json['points'] as num?)?.toInt() ?? 0,
      contributionCount: (json['contribution_count'] as num?)?.toInt() ?? 0,
    );
  }
}
