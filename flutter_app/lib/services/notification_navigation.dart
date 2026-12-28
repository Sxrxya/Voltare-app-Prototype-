import '../models/voltare_models.dart';

String? notificationRouteFor(
  Map<String, String> data,
  UserRole role,
) {
  final audience = data['audience']?.trim().toLowerCase();
  if (audience == 'college' && role != UserRole.college) return null;
  if (audience == 'candidate' && role != UserRole.candidate) return null;

  final type = data['type']?.toUpperCase();
  var route = data['route'] ?? data['relatedRoute'];
  // The message asks the candidate to open My Applications, so go there.
  if (type != null && type.startsWith('APPLICATION_')) {
    route = '/candidate/applications';
  }
  if (route == null) {
    switch (type) {
      case 'NEW_JOB':
      case 'JOB_OPPORTUNITY':
        final jobId = data['recordId'] ?? data['jobId'];
        if (jobId != null && jobId.isNotEmpty) {
          route = '/jobs/${Uri.encodeComponent(jobId)}';
        }
        break;
      case 'INTERVIEW_SCHEDULED':
      case 'INTERVIEW_REMINDER':
      case 'PLACEMENT_ANNOUNCEMENT':
        route = '/candidate';
        break;
      case 'COLLEGE_APPROVED':
      case 'COLLEGE_REJECTED':
      case 'COLLEGE_SUSPENDED':
      case 'COLLEGE_INFO_REQUESTED':
      case 'COLLEGE_PENDING':
        route = role == UserRole.college ? '/college' : null;
        break;
      case 'ADMIN_ANNOUNCEMENT':
        route = _homeRouteForRole(role);
        break;
    }
  }
  if (route == null) return null;

  final uri = Uri.tryParse(route);
  if (uri == null ||
      uri.hasScheme ||
      uri.hasAuthority ||
      uri.hasQuery ||
      uri.hasFragment ||
      !uri.path.startsWith('/') ||
      uri.path.startsWith('//')) {
    return null;
  }

  final path = uri.path;
  if (path == '/candidate' ||
      path == '/candidate/applications' ||
      path == '/candidate/profile' ||
      path == '/candidate/edit-profile') {
    return role == UserRole.candidate ? path : null;
  }
  if (path == '/college') {
    return role == UserRole.college ? path : null;
  }
  if (path == '/recruiter') {
    return role == UserRole.recruiter ? path : null;
  }
  if (path == '/admin') {
    return role == UserRole.superAdmin ? path : null;
  }
  if (path.startsWith('/jobs/')) {
    final segments = uri.pathSegments;
    if (role == UserRole.candidate &&
        segments.length == 2 &&
        RegExp(r'^[A-Za-z0-9._~-]+$').hasMatch(segments[1])) {
      return path;
    }
  }
  return null;
}

String _homeRouteForRole(UserRole role) {
  return switch (role) {
    UserRole.candidate => '/candidate',
    UserRole.college => '/college',
    UserRole.recruiter => '/recruiter',
    UserRole.superAdmin => '/admin',
  };
}
