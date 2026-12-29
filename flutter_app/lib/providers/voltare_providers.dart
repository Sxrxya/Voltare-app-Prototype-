import '../services/auth_errors.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:firebase_auth/firebase_auth.dart' as firebase;
import 'package:dio/dio.dart' show DioException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/config/app_config.dart';
import '../data/demo_database.dart';
import '../models/career_article.dart';
import '../models/voltare_models.dart';
import '../services/career_reads_service.dart';
import '../services/fcm_notification_service.dart';
import '../services/fcm_token_registration_client.dart';
import '../services/admin_service.dart';
import '../services/adapters/demo_adapters.dart';
import '../services/secure_session_storage.dart';
import '../services/adapters/production_adapters.dart';
import '../services/adapters/service_interfaces.dart';
import '../services/dio_client.dart';
import '../services/voltare_repository.dart';

final demoDatabaseProvider = Provider<DemoDatabase>((ref) {
  return DemoDatabase.instance;
});

final dioClientProvider = Provider<VoltareDioClient>((ref) {
  final client = VoltareDioClient();
  ref.onDispose(client.dispose);
  return client;
});

/// Set while someone refreshes Career Reads by hand.
final careerReadsRefreshProvider = StateProvider<bool>((_) => false);

final careerReadsProvider =
    FutureProvider.autoDispose<List<CareerArticle>>((ref) {
  return CareerReadsService(ref.watch(dioClientProvider))
      .load(refresh: ref.read(careerReadsRefreshProvider));
});

/// Whether the signed-in administrator may do this. Unknown access shows
/// everything, because the server refuses what is not allowed.
bool adminCan(WidgetRef ref, String module, [String action = 'view']) =>
    ref.read(authProvider).user?.adminAccess?.can(module, action) ?? true;

final adminServiceProvider = Provider<AdminService>((ref) {
  return AdminService(ref.watch(dioClientProvider));
});

final authAdapterProvider = Provider<AuthServiceAdapter>((ref) {
  if (AppConfig.demoMode) {
    return DemoAuthAdapter(ref.watch(demoDatabaseProvider));
  }
  return ProductionFirebaseAuthAdapter(ref.watch(dioClientProvider));
});

final googleAuthAdapterProvider = Provider<AuthServiceAdapter>((ref) {
  return ProductionFirebaseAuthAdapter(ref.watch(dioClientProvider));
});

final jobsAdapterProvider = Provider<JobsCmsAdapter>((ref) {
  if (AppConfig.demoMode) {
    return DemoWixCmsAdapter(ref.watch(demoDatabaseProvider));
  }
  return ProductionWixCmsAdapter(ref.watch(dioClientProvider));
});

final resumeAdapterProvider = Provider<ResumeStorageAdapter>((ref) {
  if (AppConfig.demoMode) {
    return DemoResumeStorageAdapter(ref.watch(demoDatabaseProvider));
  }
  return ProductionResumeAdapter(ref.watch(dioClientProvider));
});

final backupAdapterProvider = Provider<BackupSyncAdapter>((ref) {
  if (AppConfig.demoMode) {
    return DemoTeableBackupAdapter(ref.watch(demoDatabaseProvider));
  }
  return ProductionTeableBackupAdapter(ref.watch(dioClientProvider));
});

final filloutAdapterProvider = Provider<FilloutFormAdapter>((ref) {
  if (AppConfig.demoMode) {
    return DemoFilloutFormAdapter();
  }
  return ProductionFilloutFormAdapter();
});

final pushAdapterProvider = Provider<PushNotificationAdapter>((ref) {
  if (AppConfig.demoMode) {
    return DemoPushNotificationAdapter();
  }
  return ProductionPushNotificationAdapter();
});

final fcmNotificationServiceProvider = Provider<FcmNotificationService>((ref) {
  return FcmNotificationService.instance;
});

final fcmTokenRegistrationClientProvider =
    Provider<FcmTokenRegistrationClient>((ref) {
  return VoltareFcmTokenRegistrationClient(ref.watch(dioClientProvider));
});

final fcmNotificationPermissionProvider =
    FutureProvider<FcmPermissionStatus>((ref) {
  if (AppConfig.demoMode || !AppConfig.isAndroid) {
    return FcmPermissionStatus.unavailable;
  }
  return ref.watch(fcmNotificationServiceProvider).getPermissionStatus();
});

final voltareRepositoryProvider = Provider<VoltareRepository>((ref) {
  return VoltareRepository(
    demoDb: ref.watch(demoDatabaseProvider),
    dioClient: ref.watch(dioClientProvider),
    authAdapter: ref.watch(authAdapterProvider),
    jobsAdapter: ref.watch(jobsAdapterProvider),
    resumeAdapter: ref.watch(resumeAdapterProvider),
    backupAdapter: ref.watch(backupAdapterProvider),
    filloutAdapter: ref.watch(filloutAdapterProvider),
    pushAdapter: ref.watch(pushAdapterProvider),
  );
});

class AuthSessionState {
  const AuthSessionState({
    this.user,
    this.token,
    this.pendingCollegeAuth,
    this.accountChoice,
    this.splashCompleted = false,
    this.isRestoring = true,
    this.isLoading = false,
    this.error,
  });

  final AuthUser? user;
  final String? token;
  final PendingCollegeAuth? pendingCollegeAuth;

  /// An [AccountChoiceCode] the person has to answer before going on.
  final String? accountChoice;
  final bool splashCompleted;
  final bool isRestoring;
  final bool isLoading;
  final String? error;

  bool get isAuthenticated => user != null;

  AuthSessionState copyWith({
    AuthUser? user,
    String? token,
    PendingCollegeAuth? pendingCollegeAuth,
    bool clearPendingCollegeAuth = false,
    String? accountChoice,
    bool clearUser = false,
    bool? splashCompleted,
    bool? isRestoring,
    bool? isLoading,
    String? error,
    bool clearError = false,
  }) {
    return AuthSessionState(
      user: clearUser ? null : (user ?? this.user),
      token: clearUser ? null : (token ?? this.token),
      pendingCollegeAuth: clearPendingCollegeAuth
          ? null
          : (pendingCollegeAuth ?? this.pendingCollegeAuth),
      // Asked once: any later change of state drops it.
      accountChoice: accountChoice,
      splashCompleted: splashCompleted ?? this.splashCompleted,
      isRestoring: isRestoring ?? this.isRestoring,
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class AuthController extends StateNotifier<AuthSessionState> {
  AuthController(this._ref) : super(const AuthSessionState()) {
    _restoreSession();
  }

  final Ref _ref;
  StreamSubscription<String>? _tokenRefreshSub;

  VoltareRepository get _repo => _ref.read(voltareRepositoryProvider);

  bool get _canRegisterFcmToken =>
      !AppConfig.demoMode &&
      AppConfig.hasBackendUrl &&
      (AppConfig.isAndroid ||
          (AppConfig.isWeb && AppConfig.hasFirebaseWebVapidKey));

  String get _currentPlatformName => AppConfig.isWeb ? 'web' : 'android';

  Future<void> _syncDeviceTokenForSession(AuthUser? user) async {
    if (user == null || !_canRegisterFcmToken) return;
    try {
      final fcm = _ref.read(fcmNotificationServiceProvider);
      final tokenClient = _ref.read(fcmTokenRegistrationClientProvider);
      _tokenRefreshSub ??= fcm.onTokenRefresh.listen((refreshedToken) {
        if (!mounted || !state.isAuthenticated) return;
        unawaited(
          tokenClient
              .registerDeviceToken(
                token: refreshedToken,
                platform: _currentPlatformName,
              )
              .catchError((_) {}),
        );
      });
      final token = await fcm.getDeviceToken();
      if (token != null && token.isNotEmpty) {
        await tokenClient.registerDeviceToken(
          token: token,
          platform: _currentPlatformName,
        );
      }
    } catch (_) {
      // Push token sync must never block authentication.
    }
  }

  Future<void> _unregisterDeviceTokenOnLogout() async {
    if (!_canRegisterFcmToken) return;
    try {
      final token =
          _ref.read(fcmNotificationServiceProvider).currentDeviceToken;
      if (token != null && token.isNotEmpty) {
        await _ref
            .read(fcmTokenRegistrationClientProvider)
            .removeDeviceToken(token: token);
      }
    } catch (_) {
      // Proceed with logout even if backend token cleanup fails.
    }
  }

  @override
  void dispose() {
    unawaited(_tokenRefreshSub?.cancel());
    super.dispose();
  }

  Future<void> _restoreSession() async {
    try {
      var user = await _repo.authAdapter.restoreCurrentUser(state.token);
      if (user == null &&
          AppConfig.demoMode &&
          AppConfig.supportsGoogleSignIn) {
        user = await _ref
            .read(googleAuthAdapterProvider)
            .restoreCurrentUser(state.token);
      }
      state = state.copyWith(
        user: user,
        isRestoring: false,
        clearError: true,
      );
      if (user != null) {
        await _ref.read(voltareDataProvider.notifier).refreshAll();
        unawaited(_syncDeviceTokenForSession(user));
      }
    } catch (error) {
      state = state.copyWith(
        isRestoring: false,
        error: authErrorMessage(error),
      );
    }
  }

  void completeSplash() {
    if (!state.splashCompleted) {
      state = state.copyWith(splashCompleted: true);
    }
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }

  Future<bool> signInWithGoogle() async {
    state = state.copyWith(isLoading: true, clearError: true);

    try {
      final result =
          await _ref.read(googleAuthAdapterProvider).signInWithGoogle();

      state = state.copyWith(
        user: result.user,
        token: result.token,
        isLoading: false,
      );

      await _ref.read(voltareDataProvider.notifier).refreshAll();
      return true;
    } catch (e) {
      _signInFailed(e);
      return false;
    }
  }

  Future<OtpChallengeResult?> sendPhoneOtp(String phone) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final res = await _repo.authAdapter.sendPhoneOtp(phone: phone);
      state = state.copyWith(isLoading: false);
      return res;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: authErrorMessage(e));
      return null;
    }
  }

  Future<bool> verifyPhoneOtp({
    required String phone,
    required String code,
    String? verificationId,
  }) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final res = await _repo.authAdapter.verifyPhoneOtp(
        phone: phone,
        code: code,
        verificationId: verificationId,
      );
      state = state.copyWith(
        user: res.user,
        token: res.token,
        isLoading: false,
      );
      await _ref.read(voltareDataProvider.notifier).refreshAll();
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: authErrorMessage(e));
      return false;
    }
  }

  /// Empty when it cannot be loaded: the person can still type everything.
  Future<Map<String, dynamic>> loadCandidateDetails() async {
    final user = state.user;
    final known = {'fullName': user?.fullName, 'phone': user?.phone};
    try {
      final saved = await _repo.authAdapter.loadCandidateDetails();
      return {...known, for (final e in saved.entries) if ('${e.value ?? ''}'.isNotEmpty) e.key: e.value};
    } catch (_) {
      return known;
    }
  }

  /// Null once saved, or why it was not.
  Future<String?> saveCandidateDetails(CandidateDetails details) async {
    try {
      final user = await _repo.authAdapter.saveCandidateDetails(details);
      state = state.copyWith(user: user);
      unawaited(_ref.read(voltareDataProvider.notifier).refreshAll());
      return null;
    } catch (error) {
      return detailsErrorMessage(error);
    }
  }

  Future<bool> registerCandidate({
    required CandidateDetails details,
    required String email,
    required String password,
  }) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final res = await _repo.authAdapter.registerCandidate(
        details: details,
        email: email,
        password: password,
      );
      state = state.copyWith(
        user: res.user,
        token: res.token,
        isLoading: false,
      );
      await _ref.read(voltareDataProvider.notifier).refreshAll();
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: authErrorMessage(e));
      return false;
    }
  }

  static String? _choiceIn(Object error) => error is AppSessionException &&
          (error.code == AccountChoiceCode.newAccount ||
              error.code == AccountChoiceCode.candidateAccount)
      ? error.code
      : null;

  /// Shows [error], or the question it stands for.
  void _signInFailed(Object error) {
    final choice = _choiceIn(error);
    state = choice == null
        ? state.copyWith(
            isLoading: false,
            error: authErrorMessage(error),
            clearUser: true,
          )
        : state.copyWith(
            isLoading: false,
            clearError: true,
            clearUser: true,
            accountChoice: choice,
          );
  }

  /// The adapter that made the current sign-in: Google is live in demo mode too.
  AuthServiceAdapter get _signedInAdapter => AppConfig.demoMode
      ? _ref.read(googleAuthAdapterProvider)
      : _repo.authAdapter;

  Future<bool> continueAsCandidate() async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final result = await _signedInAdapter.continueAsCandidate();
      state = state.copyWith(
        user: result.user,
        token: result.token,
        isLoading: false,
      );
      await _ref.read(voltareDataProvider.notifier).refreshAll();
      unawaited(_syncDeviceTokenForSession(result.user));
      return true;
    } catch (error) {
      _signInFailed(error);
      return false;
    }
  }

  Future<bool> continueAsCollege() async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final pending = await _signedInAdapter.continueAsCollege();
      state = state.copyWith(pendingCollegeAuth: pending, isLoading: false);
      return true;
    } catch (error) {
      _signInFailed(error);
      return false;
    }
  }

  /// Returns what went wrong, or null once the administrator has been asked.
  Future<String?> requestCollegeAccount(String institutionName) async {
    try {
      await _signedInAdapter.requestCollegeAccount(institutionName);
      await _signedInAdapter.signOut();
      return null;
    } catch (error) {
      return authErrorMessage(error);
    }
  }

  Future<bool> signInCollegeWithEmail(String email, String password) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final outcome = await _repo.authAdapter.signInCollegeWithEmail(
        email: email,
        password: password,
      );
      if (outcome.isAuthenticated) {
        final session = outcome.session!;
        state = state.copyWith(
          user: session.user,
          token: session.token,
          clearPendingCollegeAuth: true,
          isLoading: false,
        );
        await _ref.read(voltareDataProvider.notifier).refreshAll();
        unawaited(_syncDeviceTokenForSession(session.user));
        return true;
      }
      state = state.copyWith(
        pendingCollegeAuth: outcome.pending,
        clearUser: true,
        isLoading: false,
      );
      return false;
    } catch (e) {
      _signInFailed(e);
      return false;
    }
  }

  Future<bool> startCollegeRegistration({
    required String representativeName,
    required String email,
    required String password,
    required String phone,
    required String institutionName,
    required String designation,
    required String address,
  }) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final outcome = await _repo.authAdapter.startCollegeRegistration(
        representativeName: representativeName,
        email: email,
        password: password,
        phone: phone,
        institutionName: institutionName,
        designation: designation,
        address: address,
      );
      if (outcome.isAuthenticated) {
        final session = outcome.session!;
        state = state.copyWith(
          user: session.user,
          token: session.token,
          clearPendingCollegeAuth: true,
          isLoading: false,
        );
        await _ref.read(voltareDataProvider.notifier).refreshAll();
        unawaited(_syncDeviceTokenForSession(session.user));
        return true;
      }
      state = state.copyWith(
        pendingCollegeAuth: outcome.pending,
        clearUser: true,
        isLoading: false,
        error: 'Your sign-in was created, but the request could not be sent. '
            'Check your connection and send it again.',
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: authErrorMessage(e),
      );
      return false;
    }
  }

  Future<bool> resendCollegeVerificationEmail() async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      await _repo.authAdapter.resendCollegeVerificationEmail();
      state = state.copyWith(isLoading: false);
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: authErrorMessage(e));
      return false;
    }
  }

  Future<bool> completeCollegeRegistration({
    required String representativeName,
    required String phone,
    required String institutionName,
    required String designation,
    required String address,
  }) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final outcome = await _repo.authAdapter.completeCollegeRegistration(
        representativeName: representativeName,
        phone: phone,
        institutionName: institutionName,
        designation: designation,
        address: address,
      );
      if (outcome.isAuthenticated) {
        final session = outcome.session!;
        state = state.copyWith(
          user: session.user,
          token: session.token,
          clearPendingCollegeAuth: true,
          isLoading: false,
        );
        await _ref.read(voltareDataProvider.notifier).refreshAll();
        unawaited(_syncDeviceTokenForSession(session.user));
        return true;
      }
      state = state.copyWith(
        pendingCollegeAuth: outcome.pending,
        isLoading: false,
      );
      return false;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: authErrorMessage(e));
      return false;
    }
  }

  Future<void> cancelPendingCollegeRegistration() async {
    final adapter = _repo.authAdapter;
    await adapter.cancelPendingCollegeRegistration();
    state = state.copyWith(
      clearPendingCollegeAuth: true,
      clearError: true,
      isLoading: false,
    );
  }

  Future<String> sendCandidateVerification() async {
    final user = firebase.FirebaseAuth.instance.currentUser;
    if (user == null) return 'Sign in to verify your email.';
    try {
      await user.reload();
      final refreshed = firebase.FirebaseAuth.instance.currentUser;
      if (refreshed?.emailVerified == true) {
        final token = await refreshed?.getIdToken(true);
        _ref.read(dioClientProvider).setToken(token);
        return 'Email verified. You can submit your application now.';
      }
      await refreshed?.sendEmailVerification();
      return 'Check your inbox. After verification, return and tap this button again.';
    } on firebase.FirebaseAuthException {
      return 'Verification could not be completed. Please try again shortly.';
    }
  }

  Future<void> refreshUserSession() async {
    final user = await _repo.authAdapter.restoreCurrentUser(state.token);
    if (user != null) {
      state = state.copyWith(user: user);
      await _ref.read(voltareDataProvider.notifier).refreshAll();
    }
  }

  /// Sends a rejected college registration back for review. Empty answers keep
  /// what was submitted before.
  Future<void> resubmitCollege({
    String representativeName = '',
    String phone = '',
    String institutionName = '',
    String designation = '',
    String address = '',
  }) async {
    final current = state.user;
    if (current == null || current.role != UserRole.college) return;
    final response = await _repo.dioClient.raw.post<Map<String, dynamic>>(
      '/api/profile/college-resubmit',
      data: {
        for (final MapEntry(:key, :value) in {
          'fullName': representativeName,
          'phone': phone,
          'institutionName': institutionName,
          'collegeName': institutionName,
          'representativeDesignation': designation,
          'institutionAddress': address,
        }.entries)
          if (value.trim().isNotEmpty) key: value.trim(),
      },
    );
    final json = response.data?['user'] as Map<String, dynamic>?;
    if (json != null && state.user?.id == current.id) {
      state = state.copyWith(user: AuthUser.fromJson(json));
    }
  }

  /// Saves the details an approved college may change itself.
  Future<void> updateCollegeDetails(Map<String, String> details) async {
    final response = await _repo.dioClient.raw.patch<Map<String, dynamic>>(
      '/api/profile',
      data: details,
      options: VoltareDioClient.inlineErrors(),
    );
    final json = response.data?['user'] as Map<String, dynamic>?;
    if (json != null) state = state.copyWith(user: AuthUser.fromJson(json));
  }

  bool get signsInWithPassword => _signedInAdapter.signsInWithPassword;

  /// What the server allows and offers to someone who wants to leave.
  Future<DeletionOptions> deletionOptions() async {
    if (AppConfig.demoMode) return const DeletionOptions(enabled: false);
    try {
      final response = await _repo.dioClient.raw.get<Map<String, dynamic>>(
        '/api/account/deletion',
        options: VoltareDioClient.inlineErrors(),
      );
      return DeletionOptions.fromJson(response.data ?? const {});
    } on DioException catch (error) {
      // A server without this feature.
      if (error.response?.statusCode == 404) {
        return const DeletionOptions(enabled: false);
      }
      rethrow;
    }
  }

  /// Deletes the account for good after confirming who is asking, and signs
  /// out. [offer] is the retention the person was asked about, and [retain]
  /// their answer. Throws a message that can be shown when it did not work.
  Future<DeletionResult> deleteAccount({
    String? password,
    RetentionOffer? offer,
    bool retain = false,
  }) async {
    final DeletionResult result;
    try {
      await _signedInAdapter.confirmIdentity(password: password);
      final response = await _repo.dioClient.raw.post<Map<String, dynamic>>(
        '/api/account/deletion',
        data: {
          'confirm': 'DELETE',
          if (offer != null)
            'retention': {
              'retain': retain,
              'months': offer.months,
              'policyVersion': offer.policyVersion,
            },
        },
        options: VoltareDioClient.inlineErrors(),
      );
      result = DeletionResult.fromJson(response.data ?? const {});
    } catch (error) {
      throw AppSessionException(authErrorMessage(error));
    }
    await signOut();
    return result;
  }

  Future<void> updateProfile(AuthUser updatedUser) async {
    final saved = await _repo.updateProfile(updatedUser);
    state = state.copyWith(user: saved);
    await _ref.read(voltareDataProvider.notifier).refreshAll();
  }

  Future<void> toggleVciAssessment() async {
    final current = state.user;
    if (current == null) return;
    await updateProfile(
      current.copyWith(hasCompletedVci: !current.hasCompletedVci),
    );
  }

  Future<void> uploadResume({
    required String fileName,
    required String mimeType,
    required Uint8List bytes,
  }) async {
    final current = state.user;
    if (current == null) return;
    final rec = await _repo.uploadResume(
      user: current,
      fileName: fileName,
      mimeType: mimeType,
      bytes: bytes,
    );
    state = state.copyWith(
      user: current.copyWith(
        resumeId: rec.resumeId,
        resumeName: rec.fileName,
      ),
    );
  }

  Future<void> deleteResume() async {
    final current = state.user;
    if (current == null || current.resumeId == null) return;
    await _repo.deleteResume(current.resumeId!, current.id);
    state = state.copyWith(user: current.copyWith(clearResume: true));
  }

  Future<void> uploadProfilePicture({
    required String fileName,
    required String mimeType,
    required Uint8List bytes,
  }) async {
    final current = state.user;
    if (current == null) return;
    if (!AppConfig.demoMode && AppConfig.hasBackendUrl) {
      final res = await _repo.dioClient.raw.post<Map<String, dynamic>>(
        '/api/profile/avatar',
        data: {
          'fileName': fileName,
          'mimeType': mimeType,
          'contentBase64': base64Encode(bytes),
        },
      );
      final userJson = res.data?['user'] as Map<String, dynamic>?;
      if (userJson != null) {
        state = state.copyWith(user: AuthUser.fromJson(userJson));
      }
    }
  }

  Future<void> signOut() async {
    await _unregisterDeviceTokenOnLogout();
    if (!AppConfig.demoMode && AppConfig.hasBackendUrl) {
      try {
        final sessionId = await SecureSessionStorage.instance.readSessionId();
        await _ref.read(dioClientProvider).raw.post<Map<String, dynamic>>(
          '/api/auth/logout',
          data: {
            if (sessionId != null && sessionId.isNotEmpty)
              'sessionId': sessionId,
          },
        );
      } catch (_) {}
    }
    await SecureSessionStorage.instance.clearSession();
    await _tokenRefreshSub?.cancel();
    _tokenRefreshSub = null;
    await _repo.authAdapter.signOut();
    if (AppConfig.demoMode && AppConfig.supportsGoogleSignIn) {
      await _ref.read(googleAuthAdapterProvider).signOut();
    }
    state = AuthSessionState(
      splashCompleted: state.splashCompleted,
      isRestoring: false,
    );
  }

  Future<void> logoutAllDevices() async {
    if (!AppConfig.demoMode && AppConfig.hasBackendUrl) {
      try {
        await _ref.read(dioClientProvider).raw.post<Map<String, dynamic>>(
              '/api/auth/logout-all',
            );
      } catch (_) {}
    }
    await signOut();
  }

  Future<bool> signInWithEmail(String email, String password) async {
    state = state.copyWith(isLoading: true, clearError: true);

    try {
      final result = await _repo.authAdapter.signInWithEmail(
        email: email,
        password: password,
      );

      state = state.copyWith(
        user: result.user,
        token: result.token,
        isLoading: false,
      );

      await _ref.read(voltareDataProvider.notifier).refreshAll();
      return true;
    } catch (e) {
      _signInFailed(e);
      return false;
    }
  }

  /// Asks for the password again before a sensitive change.
  Future<void> confirmAdminIdentity({String? password}) =>
      _signedInAdapter.confirmIdentity(password: password);

  Future<void> sendAdminVerificationEmail() =>
      _signedInAdapter.resendCollegeVerificationEmail();

  /// After the email link was opened: asks the server what is open now.
  Future<void> reloadAdmin() async =>
      state = state.copyWith(user: await _signedInAdapter.reloadAdmin());

  /// Replaces the temporary password. The change ends every earlier sign-in,
  /// this one too, so the administrator is signed in again with the new one.
  Future<void> chooseAdminPassword({
    required String temporary,
    required String password,
  }) async {
    final email = state.user!.email;
    await _signedInAdapter.confirmIdentity(password: temporary);
    await _repo.dioClient.raw.post<Map<String, dynamic>>(
      '/api/admin/password',
      data: {'password': password},
      options: VoltareDioClient.inlineErrors(),
    );
    await signInAsAdmin(email, password);
  }

  /// The server reports the current access with every check for new requests.
  void updateAdminAccess(AdminAccess access) {
    final user = state.user;
    if (user != null && user.adminAccess != access) {
      state = state.copyWith(user: user.copyWith(adminAccess: access));
    }
  }

  Future<bool> signInAsAdmin(String email, String password,
      {String? authenticatorCode}) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final result = await _repo.authAdapter.signInWithAdminEmail(
        authenticatorCode: authenticatorCode,
        email: email,
        password: password,
      );
      if (result.user.role != UserRole.superAdmin) {
        throw AppSessionException(
          'This account is not authorized for administrator access.',
          code: 'ADMIN_ACCESS_DENIED',
        );
      }
      state = state.copyWith(
        user: result.user,
        token: result.token,
        isLoading: false,
      );
      return true;
    } catch (error) {
      state = state.copyWith(
        clearUser: true,
        isLoading: false,
        error: authErrorMessage(error),
      );
      return false;
    }
  }
}

final authProvider =
    StateNotifierProvider<AuthController, AuthSessionState>((ref) {
  return AuthController(ref);
});

class VoltareDataState {
  const VoltareDataState({
    this.jobs = const [],
    this.applications = const [],
    this.colleges = const [],
    this.students = const [],
    this.drives = const [],
    this.notifications = const [],
    this.syncLogs = const [],
    this.collegeDashboard,
    this.isLoading = false,
    this.isLoadingJobs = false,
    this.jobsFailed = false,
  });

  final List<JobRecord> jobs;
  final List<ApplicationRecord> applications;
  final List<CollegeOrgRecord> colleges;
  final List<StudentRecord> students;
  final List<CampusDrive> drives;
  final List<NotificationItem> notifications;
  final List<SyncLogEvent> syncLogs;
  final CollegeDashboardData? collegeDashboard;
  final bool isLoading;

  /// Whether the job list itself is being fetched, unlike [isLoading], which
  /// also covers everything loaded after it.
  final bool isLoadingJobs;

  /// Whether the latest job fetch failed. Stays set until one succeeds.
  final bool jobsFailed;

  List<JobRecord> get openJobs => jobs.where((j) => j.isOpen).toList();
  int get unreadNotificationsCount =>
      notifications.where((n) => !n.read).length;

  VoltareDataState copyWith({
    List<JobRecord>? jobs,
    List<ApplicationRecord>? applications,
    List<CollegeOrgRecord>? colleges,
    List<StudentRecord>? students,
    List<CampusDrive>? drives,
    List<NotificationItem>? notifications,
    List<SyncLogEvent>? syncLogs,
    CollegeDashboardData? collegeDashboard,
    bool? isLoading,
    bool? isLoadingJobs,
    bool? jobsFailed,
  }) {
    return VoltareDataState(
      jobs: jobs ?? this.jobs,
      applications: applications ?? this.applications,
      colleges: colleges ?? this.colleges,
      students: students ?? this.students,
      drives: drives ?? this.drives,
      notifications: notifications ?? this.notifications,
      syncLogs: syncLogs ?? this.syncLogs,
      collegeDashboard: collegeDashboard ?? this.collegeDashboard,
      isLoading: isLoading ?? this.isLoading,
      isLoadingJobs: isLoadingJobs ?? this.isLoadingJobs,
      jobsFailed: jobsFailed ?? this.jobsFailed,
    );
  }
}

class VoltareDataController extends StateNotifier<VoltareDataState> {
  VoltareDataController(this._ref) : super(const VoltareDataState());

  final Ref _ref;

  VoltareRepository get _repo => _ref.read(voltareRepositoryProvider);

  Future<void> refreshAll() async {
    final user = _ref.read(authProvider).user;
    state = state.copyWith(isLoading: true);
    try {
      if (user != null &&
          user.role == UserRole.college &&
          !user.isCollegeApproved) {
        final notifs = await _repo.loadNotifications(user.id);
        state = VoltareDataState(
          notifications: notifs,
          isLoading: false,
        );
        return;
      }

      final includeClosed = user != null &&
          (user.role == UserRole.superAdmin || user.role == UserRole.recruiter);

      state = state.copyWith(isLoadingJobs: true);
      final List<JobRecord> jobs;
      try {
        jobs = await _repo.loadJobs(
          includeClosed: includeClosed,
          // Candidate screens show their own error and Retry.
          inlineErrors: user?.role == UserRole.candidate,
        );
      } catch (_) {
        if (_ref.read(authProvider).user?.id == user?.id) {
          state = state.copyWith(isLoadingJobs: false, jobsFailed: true);
        }
        rethrow;
      }
      if (_ref.read(authProvider).user?.id != user?.id) return;
      state = state.copyWith(
        jobs: jobs,
        isLoadingJobs: false,
        jobsFailed: false,
      );
      if (user == null) {
        state = state.copyWith(jobs: jobs, isLoading: false);
        return;
      }

      if (!AppConfig.demoMode && user.role == UserRole.college) {
        final notices=await _repo.loadNotifications(user.id);
        if(_ref.read(authProvider).user?.id!=user.id)return;
        state = VoltareDataState(jobs:jobs,notifications:notices,isLoading: false);
        return;
      }
      // These reads are independent. Keep applications recoverable and attach
      // error handlers immediately so a failed request cannot become unhandled.
      final results = await Future.wait<Object?>([
        _repo.loadApplications(forUser: user).then<List<ApplicationRecord>?>(
          (items) => items,
          onError: (_, __) => null,
        ),
        _repo.loadNotifications(user.id),
        _repo.loadDrives(
          collegeId: user.role == UserRole.college ? user.collegeId : null,
        ),
      ]);
      if (_ref.read(authProvider).user?.id != user.id) return;
      final apps = results[0] as List<ApplicationRecord>?;
      final notifs = results[1] as List<NotificationItem>;
      final drives = results[2] as List<CampusDrive>;
      if (apps != null) state = state.copyWith(applications: apps);

      CollegeDashboardData? collegeDash;
      List<StudentRecord> students = state.students;
      List<CollegeOrgRecord> colleges = state.colleges;
      List<SyncLogEvent> syncLogs = state.syncLogs;

      if (user.role == UserRole.college && user.collegeId != null) {
        collegeDash = await _repo.loadCollegeDashboard(user.collegeId!);
        students = await _repo.loadStudents(collegeId: user.collegeId);
      } else if (user.role == UserRole.superAdmin ||
          user.role == UserRole.recruiter) {
        students = await _repo.loadStudents();
        colleges = await _repo.loadColleges();
        syncLogs = await _repo.loadSyncLogs();
      }

      state = state.copyWith(
        jobs: jobs,
        applications: apps ?? state.applications,
        notifications: notifs,
        drives: drives,
        collegeDashboard: collegeDash,
        students: students,
        colleges: colleges,
        syncLogs: syncLogs,
        isLoading: false,
      );
    } catch (_) {
      state = state.copyWith(isLoading: false);
    }
  }

  DateTime? _applicationsCheckedAt;

  /// Picks up decisions recruitment made in Teable without reloading jobs and
  /// everything else. Returns false when the list could not be refreshed; the
  /// one on screen stays.
  Future<bool> refreshApplications({bool force = false}) async {
    final user = _ref.read(authProvider).user;
    if (user?.role != UserRole.candidate) return true;
    final now = DateTime.now();
    final last = _applicationsCheckedAt;
    if (!force &&
        last != null &&
        now.difference(last) < const Duration(seconds: 15)) {
      return true;
    }
    _applicationsCheckedAt = now;
    try {
      final latest =
          await _repo.loadApplications(forUser: user, inlineErrors: true);
      if (mounted && _ref.read(authProvider).user?.id == user!.id) {
        state = state.copyWith(applications: latest);
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Adds confirmed submissions without waiting for the next full reload.
  void addApplications(Iterable<ApplicationRecord> confirmed) {
    final added = {for (final item in confirmed) item.applicationId: item};
    if (added.isEmpty) return;
    state = state.copyWith(applications: [
      ...added.values,
      ...state.applications.where((item) => !added.containsKey(item.applicationId)),
    ]);
  }

  Future<JobRecord> createJob(JobRecord draft) async {
    final created = await _repo.createJob(draft);
    await refreshAll();
    return created;
  }

  Future<JobRecord> updateJob(JobRecord updated) async {
    final saved = await _repo.updateJob(updated);
    await refreshAll();
    return saved;
  }

  Future<void> toggleJobStatus(String wixRecordId, bool isOpen) async {
    await _repo.toggleJobOpen(wixRecordId, isOpen);
    await refreshAll();
  }

  Future<ApplicationRecord> submitApplication(
    JobRecord job, {
    String submissionSource = 'native',
    Map<String, dynamic>? form,
  }) async {
    final user = _ref.read(authProvider).user;
    if (user == null) {
      throw AppSessionException('Please sign in first.');
    }
    final rec = await _repo.submitApplication(
      candidate: user,
      job: job,
      submissionSource: submissionSource,
      form: form,
    );
    await refreshAll();
    return rec;
  }

  Future<void> updateApplicationStatus(
    String applicationId,
    ApplicationStatus status,
  ) async {
    await _repo.updateApplicationStatus(applicationId, status);
    await refreshAll();
  }

  Future<void> updateCollegeVerification(
    String collegeId,
    String verificationStatus,
  ) async {
    await _repo.updateCollegeVerification(collegeId, verificationStatus);
    await refreshAll();
  }

  Future<void> saveStudent(StudentRecord student) async {
    await _repo.saveStudent(student);
    await refreshAll();
  }

  Future<void> createDrive(CampusDrive drive) async {
    await _repo.createDrive(drive);
    await refreshAll();
  }

  Future<void> markNotificationRead(String id) async {
    await _repo.markNotificationRead(id);
    await refreshAll();
  }

  Future<void> markAllNotificationsRead() async {
    final uid = _ref.read(authProvider).user?.id;
    if (uid == null) return;
    await _repo.markAllNotificationsRead(uid);
    await refreshAll();
  }

  Future<void> triggerReconciliation() async {
    await _repo.triggerReconciliation(
      jobsCount: state.jobs.length,
      applicationsCount: state.applications.length,
      collegesCount: state.colleges.length,
    );
    await refreshAll();
  }

  Future<void> resetDemoData() async {
    if (!AppConfig.demoMode) return;
    await _ref.read(demoDatabaseProvider).resetToSeed();
    await _ref.read(authProvider.notifier).refreshUserSession();
    await refreshAll();
  }
}

final voltareDataProvider =
    StateNotifierProvider<VoltareDataController, VoltareDataState>((ref) {
  return VoltareDataController(ref);
});
