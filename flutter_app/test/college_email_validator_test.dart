import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voltare_app/data/demo_database.dart';
import 'package:voltare_app/models/voltare_models.dart';
import 'package:voltare_app/services/adapters/demo_adapters.dart';
import 'package:voltare_app/services/college_email_validator.dart';
import 'package:voltare_app/core/config/app_config.dart';

void main() {
  test('colleges may use institutional and personal addresses', () {
    for (final email in [
      'tpo@example.edu',
      'tpo@campus.example.ac.in',
      'principal@college.org',
      'college@gmail.com',
      ' Office@Outlook.com ',
    ]) {
      expect(validateCollegeEmail(email).isValid, isTrue, reason: email);
    }
  });

  test('malformed addresses are refused with a plain message', () {
    for (final email in ['', 'plain', 'bad@domain', 'a b@example.edu', 'a@b@c.in']) {
      final result = validateCollegeEmail(email);
      expect(result.isValid, isFalse, reason: email);
      expect(result.errorCode, 'INVALID_COLLEGE_EMAIL');
      expect(result.message, 'Enter a valid email address.');
    }
  });

  test('signing up sends the request at once and never approves it', () async {
    SharedPreferences.setMockInitialValues({});
    await DemoDatabase.instance.resetToSeed();
    final outcome = await DemoAuthAdapter(DemoDatabase.instance)
        .startCollegeRegistration(
      representativeName: 'Coordinator',
      email: 'tpo@gmail.com',
      password: 'Password123',
      phone: '9999999999',
      institutionName: 'Example College',
      designation: 'TPO',
      address: 'City',
    );
    expect(outcome.isAuthenticated, isTrue);
    expect(outcome.session!.user.role, UserRole.college);
    expect(outcome.session!.user.isCollegeApproved, isFalse);
  }, skip: !AppConfig.demoMode);
}
