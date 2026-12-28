const String kInvalidCollegeEmailMessage = 'Enter a valid email address.';

final RegExp _emailPattern = RegExp(
  r'^[^\s@]+@[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+$',
);

class CollegeEmailValidationResult {
  const CollegeEmailValidationResult.valid()
      : errorCode = null,
        message = null;
  const CollegeEmailValidationResult.invalid()
      : errorCode = 'INVALID_COLLEGE_EMAIL',
        message = kInvalidCollegeEmailMessage;

  final String? errorCode;
  final String? message;

  bool get isValid => errorCode == null;
}

/// Colleges may register with an institutional or a personal address. The
/// address only has to be real: it is verified by email, and an administrator
/// reviews the institution before any access is given.
CollegeEmailValidationResult validateCollegeEmail(String rawEmail) =>
    _emailPattern.hasMatch(rawEmail.trim().toLowerCase())
        ? const CollegeEmailValidationResult.valid()
        : const CollegeEmailValidationResult.invalid();
