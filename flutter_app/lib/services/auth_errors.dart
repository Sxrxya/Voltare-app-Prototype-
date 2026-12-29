import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../models/voltare_models.dart';

const _retry = 'We couldn’t sign you in. Please try again.';
const _offline = 'Check your internet connection and try again.';

String authErrorMessage(Object error) {
  if (error is AppSessionException) {
    return safeAuthText(error.message);
  }
  if (error is GoogleSignInException) {
    return 'Google sign-in didn’t finish. Try again or use email and password.';
  }
  if (error is FirebaseAuthException) {
    return switch (error.code) {
      'network-request-failed' => _offline,
      'wrong-password' ||
      'user-not-found' ||
      'invalid-credential' =>
        'Check your email and password and try again.',
      'email-already-in-use' => 'This email is registered. Try signing in.',
      'too-many-requests' =>
        'Too many attempts. Please wait a minute and try again.',
      _ => _retry,
    };
  }
  if (error is! DioException) return _retry;
  final data = error.response?.data;
  final code = data is Map ? data['error'] : null;
  switch (code) {
    case 'ACCOUNT_CONFLICT':
    case 'WRITE_PENDING_REVIEW':
      return 'Your profile needs review. Please contact Voltare support.';
    case 'INVALID_PROFILE':
      return 'Check your profile details and try again.';
    case 'ACCOUNT_SUSPENDED':
      return 'Your account is suspended. Please contact Voltare support.';
    case 'COLLEGE_GOOGLE_DISABLED':
    case 'EMAIL_UNVERIFIED':
    case 'INVALID_COLLEGE_EMAIL':
    case 'COLLEGE_FIELD_LOCKED':
    case 'ACCOUNT_TYPE_UNCHANGED':
    case 'ADMIN_DELETE_FORBIDDEN':
    case 'REAUTH_REQUIRED':
    case 'RETENTION_TERMS_CHANGED':
      final message = (data as Map)['message'];
      if (message is String && message.isNotEmpty) return safeAuthText(message);
    case 'SESSION_REPLACED':
      return 'You signed in on another device, which ended the session here. Sign in again to continue on this one.';
    case 'SESSION_REVOKED':
    case 'TOKEN_REVOKED':
    case 'TOKEN_EXPIRED':
      return 'Your session has ended. Please sign in again.';
    case 'PASSWORD_UNCHANGED':
      return 'Choose a password that is different from the temporary one.';
    case 'MFA_REQUIRED':
      return 'Enter the code from your authenticator app.';
  }
  return switch (error.response?.statusCode ?? 0) {
    401 => 'Your session could not be verified. Please sign in again.',
    403 => 'This account does not have access. Please contact Voltare support.',
    429 => 'Too many attempts. Please wait a minute and try again.',
    >= 500 =>
      'Voltare couldn’t load your profile. Please try signing in again in a minute.',
    0 => _offline,
    _ => _retry,
  };
}

/// Why the candidate's details were not saved. The server names the field.
String detailsErrorMessage(Object error) {
  const retry = 'Your details could not be saved. Please try again.';
  if (error is AppSessionException) return safeAuthText(error.message);
  if (error is! DioException) return retry;
  final status = error.response?.statusCode ?? 0;
  if (status == 0) return _offline;
  final data = error.response?.data;
  final message = data is Map ? data['message'] : null;
  final known = status >= 400 && status < 500 && message is String && message.isNotEmpty;
  return known ? safeAuthText(message) : retry;
}

String safeAuthText(String message) =>
    RegExp(r'DioException|StackTrace|https?://|Bearer |Exception:|RequestOptions',
                caseSensitive: false)
            .hasMatch(message)
        ? _retry
        : message;
