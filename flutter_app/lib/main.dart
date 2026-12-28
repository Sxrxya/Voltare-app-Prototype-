import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';

import 'core/config/app_config.dart';
import 'core/theme/voltare_theme.dart';
import 'models/voltare_models.dart';
import 'providers/voltare_providers.dart';
import 'router/app_router.dart';
import 'services/fcm_notification_service.dart';
import 'services/notification_navigation.dart';
import 'firebase_options.dart';
import 'widgets/voltare_error_view.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Google sign-in uses Firebase on Android and web, including in demo mode.
  var firebaseInitialized = Firebase.apps.isNotEmpty;
  final shouldInitializeFirebase =
      !AppConfig.demoMode || AppConfig.supportsGoogleSignIn;
  if (shouldInitializeFirebase && !firebaseInitialized) {
    try {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
      firebaseInitialized = true;
      debugPrint('Firebase initialized successfully.');
    } catch (err) {
      debugPrint('Firebase initialization failed: $err');
    }
  }

  if (firebaseInitialized && !AppConfig.demoMode) {
    try {
      await FirebaseAppCheck.instance.activate(
        androidProvider: kDebugMode
            ? AndroidProvider.debug
            : AndroidProvider.playIntegrity,
        webProvider: AppConfig.appCheckRecaptchaSiteKey.isNotEmpty
            ? ReCaptchaV3Provider(AppConfig.appCheckRecaptchaSiteKey)
            : null,
      );
    } catch (err) {
      debugPrint('Firebase App Check activation skipped: $err');
    }
  }

  final shouldInitFcm = firebaseInitialized &&
      !AppConfig.demoMode &&
      (AppConfig.isAndroid ||
          (AppConfig.isWeb && AppConfig.hasFirebaseWebVapidKey));
  if (shouldInitFcm) {
    try {
      await FcmNotificationService.instance.initialize();
    } on Exception catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'VOLTARE FCM',
          context: ErrorDescription('Initializing Firebase Cloud Messaging.'),
        ),
      );
    }
  }

  runApp(
    const ProviderScope(
      child: VoltareApp(),
    ),
  );
}

class VoltareApp extends ConsumerStatefulWidget {
  const VoltareApp({super.key});

  @override
  ConsumerState<VoltareApp> createState() => _VoltareAppState();
}

class _VoltareAppState extends ConsumerState<VoltareApp> {
  StreamSubscription<FcmNotificationTap>? _notificationTapSubscription;
  FcmNotificationTap? _pendingNotificationTap;

  @override
  void initState() {
    super.initState();
    final service = FcmNotificationService.instance;
    _notificationTapSubscription =
        service.notificationTaps.listen(_handleNotificationTap);
    for (final tap in service.takePendingTaps()) {
      _handleNotificationTap(tap);
    }
  }

  @override
  void dispose() {
    unawaited(_notificationTapSubscription?.cancel());
    super.dispose();
  }

  void _handleNotificationTap(FcmNotificationTap tap) {
    _pendingNotificationTap = tap;
    _navigateToPendingNotification(ref.read(authProvider));
  }

  void _navigateToPendingNotification(AuthSessionState auth) {
    if (!mounted ||
        !auth.isAuthenticated ||
        auth.isRestoring ||
        !auth.splashCompleted) {
      return;
    }

    final tap = _pendingNotificationTap;
    if (tap == null) return;

    _pendingNotificationTap = null;
    final user = auth.user!;
    final type = tap.data['type']?.toUpperCase();
    if (user.role == UserRole.college &&
        (type?.startsWith('COLLEGE_') ?? false)) {
      unawaited(ref
          .read(authProvider.notifier)
          .refreshUserSession()
          .catchError((_) {}));
    }
    final route = notificationRouteFor(tap.data, user.role);
    if (route == null) {
      if (kDebugMode) {
        debugPrint('Ignored invalid or unauthorized notification route.');
      }
      return;
    }
    if (route == '/candidate/applications') {
      unawaited(ref
          .read(voltareDataProvider.notifier)
          .refreshApplications(force: true));
    }
    ref.read(goRouterProvider).go(route);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthSessionState>(authProvider, (_, next) {
      _navigateToPendingNotification(next);
    });
    final router = ref.watch(goRouterProvider);
    final requestError = ref.watch(dioClientProvider).requestError;

    return MaterialApp.router(
      title: 'VOLTARE — Talent, Elevated',
      debugShowCheckedModeBanner: false,
      theme: VoltareTheme.buildTheme(),
      routerConfig: router,
      builder: (context, child) => ValueListenableBuilder<String?>(
        valueListenable: requestError,
        builder: (context, message, app) {
          if (message == null) return app ?? const SizedBox.shrink();
          return VoltareErrorView(
            message: message,
            onRetry: () async {
              final dioClient = ref.read(dioClientProvider);
              if (!await dioClient.checkConnection()) return;
              dioClient.clearRequestError();
              if (ref.read(authProvider).isAuthenticated) {
                await ref.read(voltareDataProvider.notifier).refreshAll();
              }
            },
          );
        },
        child: child,
      ),
    );
  }
}
