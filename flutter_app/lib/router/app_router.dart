import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../core/config/app_config.dart';
import '../models/voltare_models.dart';
import '../providers/voltare_providers.dart';
import '../screens/admin_login_screen.dart';
import '../screens/admin_shell.dart';
import '../screens/auth_screens.dart';
import '../screens/candidate_details_screen.dart';
import '../screens/candidate_profile_screen.dart';
import '../screens/candidate_shell.dart';
import '../screens/career_reads_screen.dart';
import '../screens/college_shell.dart';
import '../screens/job_detail_screen.dart';
import '../screens/my_applications_page.dart';
import '../screens/recruiter_shell.dart';
import '../screens/splash_screen.dart';
import '../widgets/voltare_error_view.dart';

String homeRouteForRole(UserRole role, {bool? isWeb}) {
  switch (role) {
    case UserRole.candidate:
      return '/candidate';
    case UserRole.college:
      return '/college';
    case UserRole.recruiter:
      return '/recruiter';
    case UserRole.superAdmin:
      return (isWeb ?? AppConfig.isWeb) ? '/admin' : '/admin-unavailable';
  }
}

/// Where [auth] may go when it asks for [uri]; null lets it through.
String? appRedirect(AuthSessionState auth, Uri uri, {required bool isWeb}) {
  final loc = uri.path.isEmpty ? '/' : uri.path;

  if (!isWeb && (loc == '/admin' || loc.startsWith('/admin/'))) {
    return auth.isAuthenticated ? '/admin-unavailable' : '/auth';
  }

  if (!auth.splashCompleted || auth.isRestoring) {
    if (loc == '/splash') return null;
    // Remember a direct link or refreshed page until the session is restored.
    return loc == '/' || loc == '/auth'
        ? '/splash'
        : Uri(path: '/splash', queryParameters: {'from': '$uri'}).toString();
  }
  final requested = loc == '/splash' ? uri.queryParameters['from'] ?? '' : '';

  if (!auth.isAuthenticated) {
    if (requested == '/admin/login') return requested;
    return loc == '/auth' || loc == '/admin/login' ? null : '/auth';
  }

  final user = auth.user!;
  final targetHome = homeRouteForRole(user.role, isWeb: isWeb);

  // The checks below run again for the requested page.
  if (requested.startsWith('/') &&
      !requested.startsWith('//') &&
      !requested.startsWith('/splash')) {
    return requested;
  }
  if (loc == '/splash' || loc == '/auth' || loc == '/') return targetHome;
  if (loc == '/admin/login') return targetHome;
  if (loc == '/admin-unavailable') {
    return user.role == UserRole.superAdmin && !isWeb ? null : targetHome;
  }

  // Role isolation guards
  bool within(String root) => loc == root || loc.startsWith('$root/');
  if (within('/candidate') && user.role != UserRole.candidate) {
    return targetHome;
  }
  if (user.role == UserRole.candidate) {
    const details = '/candidate/details';
    if (user.detailsRequired) return loc == details ? null : details;
    if (loc == details) return targetHome;
  }
  if (within('/college') && user.role != UserRole.college) return targetHome;
  if ((loc.startsWith('/college/') || within('/jobs')) &&
      user.role == UserRole.college &&
      !user.isCollegeApproved) {
    return '/college';
  }
  if (within('/recruiter') && user.role != UserRole.recruiter) {
    return targetHome;
  }
  if (within('/admin') && user.role != UserRole.superAdmin) return targetHome;

  return null;
}

class _RouterRefreshNotifier extends ChangeNotifier {
  _RouterRefreshNotifier(Ref ref) {
    ref.listen<AuthSessionState>(authProvider, (_, __) => notifyListeners());
  }
}

final goRouterProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = _RouterRefreshNotifier(ref);

  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: refreshNotifier,
    errorBuilder: (context, state) => VoltareErrorView(
      message: 'We could not find the page you requested.',
      onRetry: () async => context.go('/'),
    ),
    redirect: (context, state) =>
        appRedirect(ref.read(authProvider), state.uri, isWeb: AppConfig.isWeb),
    routes: [
      GoRoute(
        path: '/splash',
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: '/auth',
        builder: (context, state) => const AuthScreen(),
      ),
      GoRoute(
        path: '/admin/login',
        builder: (context, state) => const AdminLoginScreen(),
      ),
      GoRoute(
        path: '/admin-unavailable',
        builder: (context, state) => const AdminPlatformBlockedScreen(),
      ),
      GoRoute(
        path: '/candidate',
        builder: (context, state) => const CandidateShell(),
        routes: [
          GoRoute(
            path: 'applications',
            builder: (context, state) => const MyApplicationsPage(),
          ),
        ],
      ),
      GoRoute(
        path: '/candidate/details',
        builder: (context, state) => const CandidateDetailsScreen(),
      ),
      GoRoute(
        path: '/candidate/profile',
        builder: (context, state) => const CandidateProfileScreen(),
      ),
      GoRoute(
        path: '/candidate/edit-profile',
        builder: (context, state) => const CandidateEditProfileScreen(),
      ),
      GoRoute(
        path: '/candidate/career-reads',
        builder: (context, state) => const CareerReadsScreen(),
      ),
      GoRoute(
        path: '/candidate/career-reads/:id',
        builder: (context, state) =>
            CareerArticleScreen(articleId: state.pathParameters['id'] ?? ''),
      ),
      GoRoute(
        path: '/college',
        builder: (context, state) => const CollegeShell(),
      ),
      GoRoute(
        path: '/recruiter',
        builder: (context, state) => const RecruiterShell(),
      ),
      GoRoute(
        path: '/admin',
        builder: (context, state) => const AdminShell(),
      ),
      GoRoute(
        path: '/jobs/:id',
        builder: (context, state) {
          final id = state.pathParameters['id'] ?? '';
          return JobDetailScreen(jobIdOrRecordId: id);
        },
      ),
    ],
  );
});
