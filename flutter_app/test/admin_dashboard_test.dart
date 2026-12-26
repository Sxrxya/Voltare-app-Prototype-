import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:voltare_app/core/theme/voltare_theme.dart';
import 'package:voltare_app/models/voltare_models.dart';
import 'package:voltare_app/providers/voltare_providers.dart';
import 'package:voltare_app/screens/admin_dashboard_screen.dart';

import 'support/fake_api.dart';

class _Admin extends AuthController {
  _Admin(super.ref) {
    state = const AuthSessionState(
      splashCompleted: true, isRestoring: false,
      user: AuthUser(id: 'admin', email: 'a.very.long.administrator.address@voltare.example', role: UserRole.superAdmin, fullName: 'Admin'),
    );
  }
}

Map<String, Object?> _account(int i, String role) => {
      'id': '$role$i', 'email': 'person.with.a.long.address$i@example.com', 'fullName': 'Person Number $i', 'role': role,
      'status': i.isEven ? 'active' : 'inactive', 'providers': ['password', 'google.com'], 'createdAt': '2026-12-20T00:00:00Z',
      'collegeName': 'College $i', 'collegeApprovalStatus': i == 1 ? 'rejected' : 'pending',
    };

FakeReply _reply(dynamic r) {
  final query = '${r.queryParameters['query'] ?? ''}'.toLowerCase();
  return (200, switch (r.path as String) {
    '/api/admin/users' => {'items': [for (var i = 0; i < 40; i++) _account(i, 'candidate')]
        .where((u) => '${u['fullName']}'.toLowerCase().contains(query)).toList()},
    '/api/admin/colleges' => {'items': [for (var i = 0; i < 3; i++) _account(i, 'college')]},
    '/api/admin/overview' => {'counts': <String, Object?>{}, 'recentRegistrations': [_account(1, 'candidate'), _account(2, 'college')], 'recentActivity': []},
    '/api/admin/activity' => {'items': [
        {'id': '1', 'action': 'college_approved', 'targetRecordId': 'c1', 'result': 'success', 'adminUserId': 'x', 'createdAt': '2026-12-20T00:00:00Z'},
        {'id': '2', 'action': 'role_closed', 'targetRecordId': 'r1', 'result': 'success', 'adminUserId': 'x', 'createdAt': '2026-12-20T00:00:00Z'}]},
    '/api/jobs' => {'items': [for (final t in ['Data Analyst', 'Sales Lead']) {'wixRecordId': t, 'jobId': 'ID-$t', 'jobTitle': t, 'companyName': 'Acme'}]},
    '/api/blogs' => {'items': [for (final t in ['Interview tips', 'Resume help']) {'id': t, 'title': t, 'body': 'Text'}]},
    '/api/admin/reviews' => {'items': [for (final n in ['Asha', 'Ravi']) {'uid': n, 'name': n, 'email': '$n@example.com', 'type': 'Initial', 'status': 'Requested'}]},
    _ => {'items': []},
  });
}

void main() {
  setUpAll(() async {
    VoltareTheme.useSystemFontsForTest = true;
    // Flutter's test font is far wider than real text, so measure with Roboto.
    final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    await (FontLoader('Roboto')
          ..addFont(File('$fonts/Roboto-Regular.ttf').readAsBytes().then(ByteData.sublistView)))
        .load();
  });

  Future<FakeApi> open(WidgetTester tester, Size size) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = FakeApi(_reply);
    await tester.pumpWidget(ProviderScope(
      overrides: [dioClientProvider.overrideWithValue(api.client()), authProvider.overrideWith(_Admin.new)],
      child: MaterialApp(theme: VoltareTheme.buildTheme(), home: const AdminDashboardScreen()),
    ));
    await tester.pumpAndSettle();
    return api;
  }

  Future<void> go(WidgetTester tester, String section) async {
    await tester.ensureVisible(find.text(section).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(section).first);
    await tester.pumpAndSettle();
  }

  Future<void> search(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField).first, text);
    final button = find.widgetWithText(FilledButton, 'Search');
    await tester.tap(button.evaluate().isEmpty ? find.byTooltip('Search') : button);
    await tester.pumpAndSettle();
  }

  for (final size in const [Size(1920, 950), Size(1366, 600), Size(1024, 560), Size(800, 600), Size(360, 740)]) {
    testWidgets('no admin page overlaps or runs off the screen at $size', (tester) async {
      await open(tester, size);
      for (final section in ['Candidates', 'Recruiters', 'College Approvals', 'Manage Jobs', 'Blogs', 'VCI reviews', 'Recruitment', 'Admin Settings', 'Dashboard']) {
        await go(tester, section);
        expect(tester.takeException(), isNull, reason: section);
      }
      await go(tester, 'Candidates');
      final details = find.text('Details'), change = find.textContaining(RegExp('^(Suspend|Reactivate)\$'));
      expect(details, findsAtLeast(2));
      for (var i = 0; i < 2; i++) {
        final a = tester.getRect(details.at(i)), b = tester.getRect(change.at(i));
        expect(a.overlaps(b), isFalse, reason: 'actions are printed over each other');
        expect(b.right, lessThanOrEqualTo(size.width), reason: 'the action is cut off');
      }
      // The last account can be reached by scrolling down.
      await tester.scrollUntilVisible(find.text('Person Number 39'), 400,
          scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last);
      expect(tester.getRect(find.text('Person Number 39')).bottom, lessThanOrEqualTo(size.height));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('each college\'s actions sit inside its own card', (tester) async {
    await open(tester, const Size(1366, 1000));
    await go(tester, 'College Approvals');
    for (final name in ['College 0', 'College 2']) {
      final card = find.ancestor(of: find.text(name), matching: find.byType(Card));
      for (final action in ['Approve', 'Reject', 'Approve as additional placement officer']) {
        expect(find.descendant(of: card, matching: find.text(action)), findsOneWidget, reason: '$name: $action');
      }
    }
  });

  testWidgets('every page has a working search that starts empty', (tester) async {
    final api = await open(tester, const Size(1366, 1400));

    await search(tester, 'number 1');
    expect(find.text('Person Number 1'), findsOneWidget);
    expect(find.text('Person Number 2'), findsNothing);

    await go(tester, 'Candidates');
    await search(tester, 'number 39');
    expect(api.calls.last.path, anyOf('/api/admin/users', '/api/admin/colleges'));
    expect(find.text('Person Number 39'), findsOneWidget);
    expect(find.text('Person Number 1'), findsNothing);
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(find.text('Person Number 1'), findsOneWidget);
    await search(tester, 'number 39');

    for (final (section, query, shown, hidden) in [
      ('College Approvals', 'rejected', 'College 1', 'College 2'),
      ('Manage Jobs', 'sales', 'Sales Lead', 'Data Analyst'),
      ('Admin Settings', 'role closed', 'Role Closed', 'College Approved'),
    ]) {
      await go(tester, section);
      expect(find.text(shown), findsOneWidget, reason: '$section starts unfiltered');
      expect(find.text(hidden), findsOneWidget, reason: '$section starts unfiltered');
      await search(tester, query);
      expect(find.text(shown), findsOneWidget, reason: section);
      expect(find.text(hidden), findsNothing, reason: section);
    }

    for (final (section, query, shown, hidden) in [('Blogs', 'resume', 'Resume help', 'Interview tips'), ('VCI reviews', 'ravi', 'Ravi', 'Asha')]) {
      await go(tester, section);
      final box = find.byWidgetPredicate((w) => w is TextField && '${w.decoration?.hintText}'.startsWith('Search'));
      await tester.enterText(box, query);
      await tester.tap(find.widgetWithText(FilledButton, 'Search'));
      await tester.pumpAndSettle();
      expect(find.text(shown), findsOneWidget, reason: section);
      expect(find.text(hidden), findsNothing, reason: section);
    }
    expect(tester.takeException(), isNull);
  });
}
