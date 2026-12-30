import 'dart:io';

import 'package:dio/dio.dart';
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
      'emailVerified': true, 'emailType': i == 0 ? 'personal' : 'academic', 'submittedAt': '2026-12-2${i % 10}T00:00:00Z',
    };

Map<String, Object?> _queue({List<String> colleges = const ['College 0', 'College 2']}) => {'groups': {
      'colleges': {'count': colleges.length, 'items': [for (final name in colleges) {'id': name, 'title': name, 'subtitle': 'Contact', 'at': '2026-12-20T00:00:00Z'}]},
      'accountTypes': {'count': 1, 'items': [{'id': 'wrong', 'title': 'Lake College', 'subtitle': 'lake@example.com · registered as a candidate', 'at': '2026-12-20T00:00:00Z'}]},
      'roster': {'count': 0, 'items': []},
      'vci': {'count': 5, 'items': [for (var i = 0; i < 5; i++) {'id': 'v$i', 'title': 'Request $i', 'subtitle': 'First assessment · Pending'}]},
    }};

FakeReply _reply(dynamic r) {
  final query = '${r.queryParameters['query'] ?? ''}'.toLowerCase();
  return (200, switch (r.path as String) {
    '/api/admin/users' => {'items': [for (var i = 0; i < 40; i++) _account(i, 'candidate')]
        .where((u) => '${u['fullName']}'.toLowerCase().contains(query)).toList()},
    '/api/admin/colleges' => {'items': [for (var i = 0; i < 3; i++) _account(i, 'college')]},
    '/api/admin/overview' => {'counts': <String, Object?>{}, 'recentRegistrations': [_account(1, 'candidate'), _account(2, 'college')], 'recentActivity': []},
    '/api/admin/activity' => {'items': [
        {'id': '1', 'action': 'college_approved', 'targetRecordId': 'c1-raw-id', 'targetName': 'Hill College', 'actorName': 'Priya', 'previousStatus': 'pending', 'newStatus': 'approved', 'result': 'success', 'adminUserId': 'admin-raw-id', 'createdAt': '2026-12-20T00:00:00Z'},
        {'id': '2', 'action': 'role_closed', 'targetRecordId': 'r1', 'targetName': 'QA Engineer', 'actorName': 'Priya', 'result': 'success', 'adminUserId': 'x', 'actorEmail': 'priya@example.com', 'actorRole': 'super_admin', 'previousStatus': 'Open', 'newStatus': 'Closed',
          'facts': [{'label': 'Job ID', 'value': 'ID_QA_1'}, {'label': 'Company', 'value': 'Acme'}], 'changes': [{'label': 'Location', 'from': 'Chennai', 'to': 'Hyderabad'}], 'createdAt': '2026-12-20T00:00:00Z'}]},
    '/api/admin/administrators' => {'items': [], 'modules': []},
    '/api/admin/action-queue' => _queue(),
    '/api/jobs' => {'items': [for (final t in ['Data Analyst', 'Sales Lead']) {'wixRecordId': t, 'jobId': 'ID-$t', 'jobTitle': t, 'companyName': 'Acme'}]},
    '/api/blogs' => {'items': [for (final t in ['Interview tips', 'Resume help']) {'id': t, 'title': t, 'body': 'Text'}], 'substack': {'available': true}},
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

  Future<FakeApi> open(WidgetTester tester, Size size, {FakeReply? Function(RequestOptions)? answer}) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = FakeApi((r) => answer?.call(r) ?? _reply(r));
    await tester.pumpWidget(ProviderScope(
      overrides: [dioClientProvider.overrideWithValue(api.client()), authProvider.overrideWith(_Admin.new)],
      child: MaterialApp(theme: VoltareTheme.buildTheme(), home: const AdminDashboardScreen()),
    ));
    await tester.pumpAndSettle();
    return api;
  }

  Future<void> go(WidgetTester tester, String section) async {
    final entry = find.textContaining(RegExp('^$section( \\(\\d+\\))?\$')).first;
    await tester.ensureVisible(entry);
    await tester.pumpAndSettle();
    await tester.tap(entry);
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
      for (final section in ['Candidates', 'Human Resources', 'College Approvals', 'Manage Jobs', 'Career Reads', 'VCI reviews', 'Recruitment', 'Admin Management', 'Data Retention', 'Activity Log', 'Admin Settings', 'Dashboard']) {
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

  testWidgets('records of a deleted account are erased only after an authorization', (tester) async {
    var row = <String, Object?>{'id': 'gone', 'title': 'Candidate ID 2026-A', 'role': 'candidate', 'status': 'follow_up', 'eraseDue': true,
      'decision': 'granted', 'decidedAt': '2026-01-01T00:00:00Z', 'expiresAt': '2027-01-01T00:00:00Z', 'withdrawnAt': '2026-06-01T00:00:00Z',
      'preselected': true, 'policyVersion': 'v1', 'requestedAt': '2026-01-01T00:00:00Z'};
    final api = await open(tester, const Size(1366, 1400), answer: (r) => switch (r.path) {
      '/api/admin/account-deletions' => (200, {'items': [row], 'settings': {'deletionEnabled': false, 'retentionApproved': false, 'months': 12}}),
      '/api/admin/account-deletions/gone' => (200, {...row, 'person': {'name': 'Asha', 'email': 'asha@example.com'}, 'records': {'Applications': 2},
          'review': [{'table': 'ROE Inbox', 'id': 'recSigned'}]}),
      '/api/admin/account-deletions/gone/erase' => () {
          row = {...row, 'eraseDue': false, 'trash': [{'table': 'Applications', 'id': 'recOne'}]};
          return (200, <String, Object?>{});
        }(),
      _ => null,
    });
    await go(tester, 'Data Retention');
    expect(find.textContaining('Retention is not approved'), findsOneWidget);
    expect(find.textContaining('Account deletion is switched off'), findsOneWidget);
    await tester.tap(find.text('Candidate ID 2026-A'));
    await tester.pumpAndSettle();
    expect(find.textContaining('asha@example.com'), findsOneWidget);
    expect(find.text('Applications: 2'), findsOneWidget);
    expect(find.textContaining('box ticked in advance'), findsOneWidget);
    expect(find.textContaining('ROE Inbox recSigned'), findsOneWidget);
    expect(find.text('Record withdrawal of consent'), findsNothing);
    final erase = find.widgetWithText(FilledButton, 'Erase records');
    expect(tester.widget<FilledButton>(erase).onPressed, isNull);
    await tester.tap(find.textContaining('authorize the erasure'));
    await tester.pump();
    await tester.tap(erase);
    await tester.pumpAndSettle();
    expect(api.sent('POST', '/api/admin/account-deletions/gone/erase').single.data, {'confirm': 'ERASE'});
    // Teable's trash is a separate step that only a person can confirm.
    expect(find.textContaining('Applications recOne'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Confirm')).onPressed, isNull);
  });

  testWidgets('a former user is found by email and the withdrawal is recorded', (tester) async {
    const row = {'id': 'kept', 'title': 'Candidate ID 2026-B', 'role': 'candidate', 'status': 'retained', 'eraseDue': false,
      'decision': 'granted', 'expiresAt': '2027-01-01T00:00:00Z', 'dueAt': '2027-01-01T00:00:00Z', 'requestedAt': '2026-01-01T00:00:00Z'};
    final api = await open(tester, const Size(360, 740), answer: (r) => switch (r.path) {
      '/api/admin/account-deletions' => (200, {'items': r.queryParameters['email'] == 'asha@example.com' ? [row] : [],
          'settings': {'deletionEnabled': true, 'retentionApproved': true, 'months': 12, 'policyVersion': 'v1'}}),
      '/api/admin/account-deletions/kept' => (200, row),
      _ => null,
    });
    await go(tester, 'Data Retention');
    expect(find.text('No deleted account has records left.'), findsOneWidget);
    await search(tester, 'asha@example.com');
    await tester.tap(find.text('Candidate ID 2026-B'));
    await tester.pumpAndSettle();
    expect(find.text('Erase records'), findsNothing);
    await tester.tap(find.text('Record withdrawal of consent'));
    await tester.pumpAndSettle();
    expect(api.sent('POST', '/api/admin/account-deletions/kept/withdraw'), hasLength(1));
    expect(tester.takeException(), isNull);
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
      ('Manage Jobs', 'sales', 'Sales Lead', 'Data Analyst'),
      ('Activity Log', 'job closed', 'Job closed: QA Engineer', 'College approved: Hill College'),
    ]) {
      await go(tester, section);
      expect(find.text(shown), findsOneWidget, reason: '$section starts unfiltered');
      expect(find.text(hidden), findsOneWidget, reason: '$section starts unfiltered');
      await search(tester, query);
      expect(find.text(shown), findsOneWidget, reason: section);
      expect(find.text(hidden), findsNothing, reason: section);
    }

    for (final (section, query, shown, hidden) in [('Career Reads', 'resume', 'Resume help', 'Interview tips'), ('VCI reviews', 'ravi', 'Ravi', 'Asha')]) {
      await go(tester, section);
      if (section == 'VCI reviews') {
        await tester.tap(find.textContaining(RegExp(r'^Requests')));
        await tester.pumpAndSettle();
      }
      final box = find.byWidgetPredicate((w) => w is TextField && '${w.decoration?.hintText}'.startsWith('Search'));
      await tester.enterText(box, query);
      await tester.tap(find.widgetWithText(FilledButton, 'Search'));
      await tester.pumpAndSettle();
      expect(find.text(shown), findsOneWidget, reason: section);
      expect(find.text(hidden), findsNothing, reason: section);
    }
    expect(find.text('Publish'), findsNothing);

    // Colleges open on what needs review; a search looks through every status.
    await go(tester, 'College Approvals');
    expect(find.text('College 1'), findsNothing);
    await search(tester, 'rejected');
    expect(find.text('College 1'), findsOneWidget);
    expect(find.text('College 2'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the dashboard shows what is waiting, and a new request appears without a reload', (tester) async {
    var colleges = ['College 0'];
    var offline = false;
    final api = await open(tester, const Size(1366, 1600), answer: (r) => r.path != '/api/admin/action-queue' ? null
        : offline ? (503, {'message': 'Down'}) : (200, _queue(colleges: colleges)));
    expect(find.text('Needs Your Action'), findsOneWidget);
    expect(find.text('College 0'), findsOneWidget);
    expect(find.text('and 2 more'), findsOneWidget);
    expect(find.text('Student rosters to approve'), findsNothing, reason: 'nothing is waiting there');
    final loads = api.sent('GET', '/api/admin/colleges').length;

    colleges = ['College 0', 'Brand New College'];
    await tester.pump(const Duration(minutes: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('New college request: Brand New College'), findsOneWidget);
    expect(find.text('Brand New College'), findsOneWidget);
    expect(api.sent('GET', '/api/admin/colleges').length, loads + 1);

    offline = true;
    await tester.pump(const Duration(minutes: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Brand New College'), findsOneWidget, reason: 'the last list stays');
    expect(find.textContaining('Could not check for new requests'), findsOneWidget);
  });

  testWidgets('a college is approved only after confirming it was verified, and other decisions need a reason', (tester) async {
    final api = await open(tester, const Size(1366, 1200));
    await go(tester, 'College Approvals');
    final card = find.ancestor(of: find.text('College 0'), matching: find.byType(Card));
    await tester.tap(find.descendant(of: card, matching: find.text('View details')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Registered with a personal email'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    await tester.tap(find.descendant(of: card, matching: find.text('Approve')));
    await tester.pumpAndSettle();
    final approve = find.widgetWithText(FilledButton, 'Approve college');
    expect(tester.widget<FilledButton>(approve).onPressed, isNull);
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    await tester.tap(approve);
    await tester.pumpAndSettle();
    expect(api.sent('PATCH', '/api/admin/colleges/college0/approval').single.data, {'status': 'approved'});

    await tester.tap(find.descendant(of: card, matching: find.text('Ask for information')));
    await tester.pumpAndSettle();
    final send = find.widgetWithText(FilledButton, 'Send request');
    expect(tester.widget<FilledButton>(send).onPressed, isNull);
    await tester.enterText(find.widgetWithText(TextField, 'What do you need?'), 'Send the AICTE letter');
    await tester.pump();
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(api.sent('PATCH', '/api/admin/colleges/college0/approval').last.data, {'status': 'needs_info', 'reason': 'Send the AICTE letter'});
    expect(tester.takeException(), isNull);
  });

  testWidgets('a wrongly registered account is corrected after reading what is kept', (tester) async {
    final api = await open(tester, const Size(1366, 1600), answer: (r) => r.path == '/api/admin/users/wrong/account-type' && r.method == 'GET'
        ? (200, {'from': 'candidate', 'to': 'college', 'fullName': 'Ravi', 'email': 'lake@example.com', 'candidateId': 'ID-7', 'applications': 2, 'needsPassword': true}) : null);
    await tester.tap(find.text('Lake College'));
    await tester.pumpAndSettle();
    expect(find.text('ID-7'), findsOneWidget);
    expect(find.textContaining('colleges need a password'), findsOneWidget);
    final change = find.widgetWithText(FilledButton, 'Change account');
    await tester.enterText(find.widgetWithText(TextField, 'Reason (kept in the activity log)'), 'Wrong tab');
    await tester.pump();
    expect(tester.widget<FilledButton>(change).onPressed, isNull, reason: 'the applications are not confirmed yet');
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    await tester.tap(change);
    await tester.pumpAndSettle();
    expect(api.sent('POST', '/api/admin/users/wrong/account-type').single.data,
        {'to': 'college', 'reason': 'Wrong tab', 'institutionName': 'Lake College', 'confirmApplications': true});
  });

  testWidgets('the activity log names people and never shows raw account IDs', (tester) async {
    await open(tester, const Size(1366, 900));
    await go(tester, 'Activity Log');
    expect(find.text('College approved: Hill College'), findsOneWidget);
    expect(find.text('By Priya\nPending → Approved'), findsOneWidget);
    expect(find.textContaining('raw-id'), findsNothing);
  });

  testWidgets('an activity entry opens with what changed, who did it and when', (tester) async {
    for (final size in const [Size(1366, 900), Size(390, 800)]) {
      await open(tester, size);
      await go(tester, 'Activity Log');
      await tester.ensureVisible(find.text('Job closed: QA Engineer'));
      await tester.tap(find.text('Job closed: QA Engineer'));
      await tester.pumpAndSettle();
      for (final text in ['What changed', 'Status', 'Open', 'Closed', 'Location', 'Chennai', 'Hyderabad', 'Job ID', 'ID_QA_1', 'Company', 'Acme',
        'Done by', 'priya@example.com']) {
        expect(find.descendant(of: find.byType(AlertDialog), matching: find.text(text)), findsOneWidget, reason: '$text at $size');
      }
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Colleges'));
      await tester.pumpAndSettle();
      expect(find.text('Job closed: QA Engineer'), findsNothing);
      expect(find.text('College approved: Hill College'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
  });
}
