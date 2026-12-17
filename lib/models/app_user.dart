/// The signed-in user, as returned by the web system's API.
class AppUser {
  const AppUser({required this.id, required this.email, required this.name});

  final int id;
  final String email;
  final String name;

  Map<String, dynamic> toJson() => {'id': id, 'email': email, 'name': name};

  factory AppUser.fromJson(Map<String, dynamic> json) {
    final email = json['email'] as String? ?? '';
    return AppUser(
      id: (json['id'] as num).toInt(),
      email: email,
      name: json['name'] as String? ?? json['username'] as String? ?? email,
    );
  }
}
