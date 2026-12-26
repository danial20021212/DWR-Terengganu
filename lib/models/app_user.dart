/// The signed-in user, as returned by the web system's API.
class AppUser {
  const AppUser({
    required this.id,
    required this.email,
    required this.name,
    this.package,
    this.rmuCode,
    this.rmuName,
    this.userLevel,
  });

  final int id;
  final String email;
  final String name;

  /// The package the account belongs to, e.g. 3 for Package 3. Null when the
  /// account has none, or the session was saved before the app kept it.
  final int? package;

  /// The account's RMU within [package], as the reports store it, e.g. "304".
  /// Null when it has none: then it sees its whole package.
  final String? rmuCode;

  /// e.g. "Mukah". Null when the server sent none.
  final String? rmuName;

  /// One of Admin, JKR, Engineering Consultant, Site Supervisor, Site Worker.
  final String? userLevel;

  /// Admin and JKR see the reports of every package and RMU, as the server
  /// does (seesAllReports in the backend's users.js).
  bool get seesAllReports => userLevel == 'Admin' || userLevel == 'JKR';

  /// Approves and rejects reports. Which ones, and at which step, is the
  /// server's rule (dwrApproval.js in the backend).
  bool get isApprover => const {
        'Site Supervisor',
        'Engineering Consultant',
        'JKR',
        'Admin',
      }.contains(userLevel);

  /// Only a Site Worker creates reports. A session saved before the app kept
  /// the level may be one; the server has the last word either way.
  bool get createsReports => userLevel == null || userLevel == 'Site Worker';

  Map<String, dynamic> toJson() => {
        'id': id,
        'email': email,
        'name': name,
        'pkg': package,
        'rmuCode': rmuCode,
        'rmu': rmuName,
        'userLevel': userLevel,
      };

  factory AppUser.fromJson(Map<String, dynamic> json) {
    final email = json['email'] as String? ?? '';
    // The server sends "pkg" (see toUserJson in the backend's users.js).
    final package = json['pkg'] ?? json['package'];
    final level = json['userLevel'];
    final rmuCode = json['rmuCode'];
    final rmuName = json['rmu'];
    return AppUser(
      id: (json['id'] as num).toInt(),
      email: email,
      name: json['name'] as String? ?? json['username'] as String? ?? email,
      package: package is num ? package.toInt() : null,
      rmuCode: rmuCode is String && rmuCode.isNotEmpty ? rmuCode : null,
      rmuName: rmuName is String && rmuName.isNotEmpty ? rmuName : null,
      userLevel: level is String ? level : null,
    );
  }
}
