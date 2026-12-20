/// Roles come only from `profiles.role`, which the user cannot change (SDS 3.3 Auth, NFR-03).
enum UserRole {
  customer,
  driver,
  admin;

  /// Unknown or missing values give null, and the app signs the user out.
  static UserRole? fromDb(String? value) => switch (value) {
        'CUSTOMER' => UserRole.customer,
        'DRIVER' => UserRole.driver,
        'ADMIN' => UserRole.admin,
        _ => null,
      };
}

class AppUser {
  const AppUser({
    required this.id,
    required this.fullName,
    required this.email,
    this.phone,
    required this.role,
  });

  final String id;
  final String fullName;
  final String email;
  final String? phone;
  final UserRole role;

  /// Returns null when the role is not one the app knows.
  static AppUser? fromJson(Map<String, dynamic> json) {
    final role = UserRole.fromDb(json['role'] as String?);
    if (role == null) return null;
    return AppUser(
      id: json['user_id'] as String,
      fullName: json['full_name'] as String? ?? '',
      email: json['email'] as String? ?? '',
      phone: json['phone'] as String?,
      role: role,
    );
  }
}
