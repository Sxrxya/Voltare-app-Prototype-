import 'package:flutter_test/flutter_test.dart';
import 'package:voltare_app/data/demo_database.dart';
import 'package:voltare_app/models/voltare_models.dart';
import 'package:voltare_app/services/adapters/demo_adapters.dart';
import 'package:voltare_app/services/college_email_validator.dart';

void main() {
  group('validateCollegeEmail', () {
    test('blocks personal email providers with required message', () {
      const blocked = [
        'college@gmail.com',
        'tpo@yahoo.com',
        'office@outlook.com',
        'admin@hotmail.com',
        'cell@icloud.com',
        'dept@mail.gmail.com',
      ];
      for (final email in blocked) {
        final result = validateCollegeEmail(
          email,
          allowedDomains: const ['gmail.com', 'example.edu'],
        );
        expect(result.isValid, isFalse, reason: '$email must be blocked');
        expect(result.errorCode, 'PERSONAL_EMAIL_NOT_ALLOWED');
        expect(result.message, kPersonalCollegeEmailMessage);
      }
    });

    test('denies by default when allowlist is required and empty', () {
      final result = validateCollegeEmail(
        'tpo@example.edu',
        allowedDomains: const [],
        requireAllowlist: true,
      );
      expect(result.isValid, isFalse);
      expect(result.errorCode, 'COLLEGE_DOMAIN_NOT_ALLOWLISTED');
    });

    test('rejects malformed email addresses', () {
      for (final email in ['', 'plain', 'bad@domain', 'a b@example.edu']) {
        final result = validateCollegeEmail(email);
        expect(result.isValid, isFalse);
        expect(result.errorCode, 'INVALID_COLLEGE_EMAIL');
      }
    });

    test('accepts allowlisted domain and subdomain and blocks others', () {
      expect(
        validateCollegeEmail(
          'tpo@example.edu',
          allowedDomains: const ['example.edu'],
        ).isValid,
        isTrue,
      );
      expect(
        validateCollegeEmail(
          'tpo@campus.example.edu',
          allowedDomains: const ['example.edu'],
        ).isValid,
        isTrue,
      );
      expect(
        validateCollegeEmail(
          'tpo@notexample.edu',
          allowedDomains: const ['example.edu'],
        ).isValid,
        isFalse,
      );
    });
  });

  group('DemoAuthAdapter college registration', () {
    test('rejects personal email before starting verification', () async {
      final adapter = DemoAuthAdapter(DemoDatabase.instance);
      await expectLater(
        () => adapter.startCollegeRegistration(
          representativeName: 'Coordinator',
          email: 'tpo@gmail.com',
          password: 'Password123',
          phone: '9999999999',
          institutionName: 'Example College',
          designation: 'TPO',
          address: 'City',
        ),
        throwsA(
          isA<AppSessionException>().having(
            (e) => e.message,
            'message',
            kPersonalCollegeEmailMessage,
          ),
        ),
      );
    });

    test('returns pending verification before completing college registration',
        () async {
      final adapter = DemoAuthAdapter(DemoDatabase.instance);
      final outcome = await adapter.startCollegeRegistration(
        representativeName: 'Coordinator',
        email: 'tpo@example.edu',
        password: 'Password123',
        phone: '9999999999',
        institutionName: 'Example College',
        designation: 'TPO',
        address: 'City',
      );
      expect(outcome.isAuthenticated, isFalse);
      expect(outcome.pending, isNotNull);
      expect(outcome.pending!.emailVerified, isFalse);
      await adapter.cancelPendingCollegeRegistration();
    });
  });
}
