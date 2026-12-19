import '../core/config/app_config.dart';

const String kPersonalCollegeEmailMessage =
    'College registration requires an official organisation email address. Personal email addresses cannot be used.';

const String kCollegeDomainNotAllowlistedMessage =
    'College registration is restricted to verified organisation email domains. This domain is not currently allowlisted.';

const String kInvalidCollegeEmailMessage =
    'Enter a valid official organisation email address.';

const String kCollegeEmailNotVerifiedMessage =
    'Please verify your official organisation email address before completing college registration.';

const Set<String> _personalEmailDomains = {
  'gmail.com',
  'googlemail.com',
  'yahoo.com',
  'yahoo.co.in',
  'yahoo.co.uk',
  'yahoo.in',
  'ymail.com',
  'rocketmail.com',
  'outlook.com',
  'outlook.in',
  'hotmail.com',
  'hotmail.co.in',
  'hotmail.co.uk',
  'live.com',
  'live.in',
  'msn.com',
  'icloud.com',
  'me.com',
  'mac.com',
  'aol.com',
  'proton.me',
  'protonmail.com',
  'pm.me',
  'zoho.com',
  'zohomail.com',
  'zohomail.in',
  'yandex.com',
  'yandex.ru',
  'mail.com',
  'gmx.com',
  'gmx.net',
  'rediffmail.com',
  'fastmail.com',
  'tutanota.com',
  'tuta.io',
  'hey.com',
};

final RegExp _domainPattern = RegExp(
  r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+$',
);

class CollegeEmailValidationResult {
  const CollegeEmailValidationResult({
    required this.isValid,
    this.errorCode,
    this.message,
    this.domain,
  });

  final bool isValid;
  final String? errorCode;
  final String? message;
  final String? domain;
}

String? extractCollegeEmailDomain(String rawEmail) {
  final email = rawEmail.trim().toLowerCase();
  if (email.isEmpty || email.contains(RegExp(r'\s'))) return null;
  final parts = email.split('@');
  if (parts.length != 2) return null;
  final local = parts[0];
  final domain = parts[1];
  if (local.isEmpty || domain.isEmpty || !_domainPattern.hasMatch(domain)) {
    return null;
  }
  return domain;
}

bool isPersonalEmailDomain(String domain) {
  final normalized = domain.trim().toLowerCase();
  if (normalized.isEmpty) return false;
  if (_personalEmailDomains.contains(normalized)) return true;
  for (final provider in _personalEmailDomains) {
    if (normalized.endsWith('.$provider')) return true;
  }
  return false;
}

/// Validates a college organisation email on the client before authentication
/// or registration. The backend remains authoritative for allowlist enforcement.
CollegeEmailValidationResult validateCollegeEmail(
  String rawEmail, {
  List<String>? allowedDomains,
  bool requireAllowlist = false,
}) {
  final domain = extractCollegeEmailDomain(rawEmail);
  if (domain == null) {
    return const CollegeEmailValidationResult(
      isValid: false,
      errorCode: 'INVALID_COLLEGE_EMAIL',
      message: kInvalidCollegeEmailMessage,
    );
  }

  if (isPersonalEmailDomain(domain)) {
    return CollegeEmailValidationResult(
      isValid: false,
      errorCode: 'PERSONAL_EMAIL_NOT_ALLOWED',
      message: kPersonalCollegeEmailMessage,
      domain: domain,
    );
  }

  final configured = (allowedDomains ?? AppConfig.collegeAllowedDomains)
      .map((e) => e.trim().toLowerCase().replaceAll(RegExp(r'^\.+|\.+$'), ''))
      .where((e) => e.isNotEmpty && !isPersonalEmailDomain(e))
      .toList();

  if (configured.isEmpty) {
    if (requireAllowlist) {
      return CollegeEmailValidationResult(
        isValid: false,
        errorCode: 'COLLEGE_DOMAIN_NOT_ALLOWLISTED',
        message: kCollegeDomainNotAllowlistedMessage,
        domain: domain,
      );
    }
    return CollegeEmailValidationResult(isValid: true, domain: domain);
  }

  final matches = configured.any(
    (entry) => domain == entry || domain.endsWith('.$entry'),
  );
  if (!matches) {
    return CollegeEmailValidationResult(
      isValid: false,
      errorCode: 'COLLEGE_DOMAIN_NOT_ALLOWLISTED',
      message: kCollegeDomainNotAllowlistedMessage,
      domain: domain,
    );
  }

  return CollegeEmailValidationResult(isValid: true, domain: domain);
}
