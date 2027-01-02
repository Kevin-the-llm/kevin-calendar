// The passwords with which other calendar apps sign in.

/// One that the person made. The password itself is not in it.
class AppPassword {
  const AppPassword({required this.id, required this.name, this.lastUsedAt});

  factory AppPassword.fromJson(Map<String, Object?> json) {
    final lastUsedAt = json['last_used_at'] as String?;
    return AppPassword(
      id: json['id'] as String,
      name: json['name'] as String,
      lastUsedAt: lastUsedAt == null ? null : DateTime.parse(lastUsedAt),
    );
  }

  final String id;

  /// What the person calls it, like "Kitchen iPad".
  final String name;

  /// Null when no app has used it yet.
  final DateTime? lastUsedAt;
}

/// The answer to making one, and the only one that has the [password].
class NewAppPassword {
  const NewAppPassword({required this.appPassword, required this.password});

  factory NewAppPassword.fromJson(Map<String, Object?> json) => NewAppPassword(
    appPassword: AppPassword.fromJson(json['app_password'] as Map<String, Object?>),
    password: json['password'] as String,
  );

  final AppPassword appPassword;
  final String password;
}
