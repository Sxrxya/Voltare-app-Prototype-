import 'package:flutter_test/flutter_test.dart';
import 'package:voltare_app/models/voltare_models.dart';
import 'package:voltare_app/services/notification_navigation.dart';

void main() {
  group('notificationRouteFor', () {
    test('resolves job payloads for candidates', () {
      expect(
        notificationRouteFor(
          const {'type': 'NEW_JOB', 'recordId': 'VLT-101'},
          UserRole.candidate,
        ),
        '/jobs/VLT-101',
      );
    });

    test('application updates open My Applications, for candidates only', () {
      for (final type in ['APPLICATION_DECISION', 'APPLICATION_STAGE']) {
        final data = {'type': type, 'route': '/candidate', 'audience': 'candidate'};
        expect(notificationRouteFor(data, UserRole.candidate), '/candidate/applications');
        expect(notificationRouteFor(data, UserRole.college), isNull);
        expect(notificationRouteFor({'type': type}, UserRole.recruiter), isNull);
      }
    });

    test('rejects unauthorized and external routes', () {
      expect(
        notificationRouteFor(
          const {'route': '/admin'},
          UserRole.candidate,
        ),
        isNull,
      );
      expect(
        notificationRouteFor(
          const {'route': 'https://example.com'},
          UserRole.candidate,
        ),
        isNull,
      );
    });

    test('rejects unknown routes and malformed job identifiers', () {
      expect(
        notificationRouteFor(
          const {'route': '/not-a-route'},
          UserRole.candidate,
        ),
        isNull,
      );
      expect(
        notificationRouteFor(
          const {'route': '/jobs/a/b'},
          UserRole.candidate,
        ),
        isNull,
      );
    });

    test('routes college approval and rejection notifications only to colleges',
        () {
      expect(
        notificationRouteFor(
          const {
            'type': 'COLLEGE_APPROVED',
            'route': '/college',
            'audience': 'college',
          },
          UserRole.college,
        ),
        '/college',
      );
      expect(
        notificationRouteFor(
          const {
            'type': 'COLLEGE_REJECTED',
            'audience': 'college',
          },
          UserRole.college,
        ),
        '/college',
      );
      expect(
        notificationRouteFor(
          const {
            'type': 'COLLEGE_APPROVED',
            'route': '/college',
            'audience': 'college',
          },
          UserRole.candidate,
        ),
        isNull,
      );
    });

    test('blocks candidate job notifications for college accounts', () {
      expect(
        notificationRouteFor(
          const {
            'type': 'NEW_JOB',
            'recordId': 'VLT-101',
            'audience': 'candidate',
          },
          UserRole.college,
        ),
        isNull,
      );
      expect(
        notificationRouteFor(
          const {'type': 'NEW_JOB', 'recordId': 'VLT-101'},
          UserRole.college,
        ),
        isNull,
      );
    });
  });
}
