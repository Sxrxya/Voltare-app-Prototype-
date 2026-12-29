import 'voltare_models.dart';

/// An administrator account, as Super Admins manage it.
class Administrator {
  const Administrator({
    required this.id,
    required this.email,
    required this.fullName,
    required this.designation,
    required this.employeeId,
    required this.access,
    required this.active,
    required this.createdAt,
    required this.lastLoginAt,
  });

  final String id;
  final String email;
  final String fullName;
  final String designation;
  final String employeeId;
  final AdminAccess access;
  final bool active;
  final String createdAt;
  final String lastLoginAt;

  String get displayName => fullName.isEmpty ? email : fullName;

  factory Administrator.fromJson(Map<String, dynamic> json) {
    String text(String key) => json[key] as String? ?? '';
    return Administrator(
      id: text('id'),
      email: text('email'),
      fullName: text('fullName'),
      designation: text('designation'),
      employeeId: text('employeeId'),
      access: AdminAccess.fromJson({...json, 'level': json['accessType']})!,
      active: json['status'] == 'active',
      createdAt: text('createdAt'),
      lastLoginAt: text('lastLoginAt'),
    );
  }
}

/// Everyone with administrator access, and the parts of the portal that can
/// be given to an Admin or a View Only account.
typedef AdministratorList = ({
  List<Administrator> items,
  Map<String, String> modules,
});
