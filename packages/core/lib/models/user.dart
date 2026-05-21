class AppUser {
  final int id;
  final String name;
  final String email;
  final String? phone;
  final String role; // 'passenger' | 'driver' | 'admin'
  final String? fullName;

  AppUser({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    this.phone,
    this.fullName,
  });

  factory AppUser.fromJson(Map<String, dynamic> j) => AppUser(
        id: j['id'] as int,
        name: (j['name'] ?? '') as String,
        email: (j['email'] ?? '') as String,
        role: (j['profile']?['role'] ?? j['role'] ?? 'passenger') as String,
        phone: j['profile']?['phone'] as String?,
        fullName: j['profile']?['full_name'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'email': email,
        'role': role,
        'phone': phone,
        'full_name': fullName,
      };
}
