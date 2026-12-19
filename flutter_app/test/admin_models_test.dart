import 'package:flutter_test/flutter_test.dart';
import 'package:voltare_app/models/admin_models.dart';

void main() {
  test('admin user parser preserves profile details for the details view', () {
    final user = AdminManagedUser.fromJson({
      'id': 'firebase-uid',
      'email': 'candidate@example.com',
      'fullName': 'Candidate Name',
      'role': 'candidate',
      'status': 'active',
      'providers': ['google.com'],
      'createdAt': '2026-01-02T03:04:05.000Z',
      'phone': '+1 555 0100',
      'collegeId': 'college-1',
      'collegeName': 'Example College',
      'department': 'Engineering',
      'graduationYear': 2027,
      'linkedinUrl': 'https://linkedin.example/candidate',
      'companyName': 'Example Company',
      'designation': 'Coordinator',
      'address': 'Example Street',
      'collegeApprovalStatus': 'approved',
    });

    expect(user.collegeId, 'college-1');
    expect(user.collegeName, 'Example College');
    expect(user.graduationYear, 2027);
    expect(user.linkedinUrl, 'https://linkedin.example/candidate');
    expect(user.companyName, 'Example Company');
    expect(user.designation, 'Coordinator');
    expect(user.address, 'Example Street');
  });
}
