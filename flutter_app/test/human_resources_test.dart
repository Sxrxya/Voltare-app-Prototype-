import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:voltare_app/core/theme/voltare_theme.dart';
import 'package:voltare_app/models/voltare_models.dart';
import 'package:voltare_app/providers/voltare_providers.dart';
import 'package:voltare_app/screens/human_resources_panel.dart';
import 'package:voltare_app/screens/vci_reports_panel.dart';

import 'support/fake_api.dart';
import 'support/hr_vci_replies.dart';

class _Auth extends AuthController {
  _Auth(super.ref, String level) {
    state = AuthSessionState(splashCompleted: true, isRestoring: false,
        user: AuthUser(id: 'me', email: 'me@voltare.in', role: UserRole.superAdmin, fullName: 'Me', adminAccess: AdminAccess(level: level, modules: const ['recruiters', 'vci'], state: 'active')));
  }
}

void main() {
  setUpAll(() => VoltareTheme.useSystemFontsForTest = true);
  late FakeApi api;

  Future<void> open(WidgetTester tester, Widget child, {Size size = const Size(1366, 900), String level = 'super_admin'}) async {
    tester.view..physicalSize = size..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    api = FakeApi((r) => hrVciReply(r) ?? (404, {'message': r.path}));
    await tester.pumpWidget(ProviderScope(
      overrides: [authProvider.overrideWith((ref) => _Auth(ref, level)), dioClientProvider.overrideWithValue(api.client())],
      child: MaterialApp(theme: VoltareTheme.buildTheme(), home: Scaffold(body: child)),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pumpAndSettle();
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  const hr = HumanResourcesPanel(accounts: Text('ACCOUNTS LIST'));

  for (final size in const [Size(1366, 900), Size(820, 900), Size(360, 740)]) {
    testWidgets('overview, details and VCI reports fit at $size', (tester) async {
      await open(tester, hr, size: size);
      expect(tester.takeException(), isNull);
      expect(find.text('57.8%'), findsWidgets);
      await tester.scrollUntilVisible(find.text('ravi@voltare.in'), 300, scrollable: find.byType(Scrollable).first);
      await tap(tester, find.text('ravi@voltare.in'));
      expect(tester.takeException(), isNull);
      expect(find.text('Assigned to them'), findsOneWidget);
      await open(tester, const SingleChildScrollView(padding: EdgeInsets.all(20), child: VciReportsPanel()), size: size);
      await tap(tester, find.textContaining('Identity Conflict'));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('people with one name stay apart, and unassigned work is separate', (tester) async {
    await open(tester, hr, size: const Size(1366, 2400));
    expect(find.text('Asha Rao'), findsNWidgets(4)); // twice in the chart, twice as a card
    expect(find.text('asha.two@voltare.in'), findsNWidgets(2)); // the chart tells them apart too
    expect(find.text('Unassigned applications'), findsOneWidget);
    expect(find.text('Not assigned'), findsOneWidget);
    expect(find.text('Not a final hiring decision'), findsOneWidget);
    expect(find.textContaining('433 of 3101 decisions'), findsNWidgets(2));
    await tester.enterText(find.byType(TextField).last, 'ravi');
    await tester.pumpAndSettle();
    expect(find.text('Asha Rao'), findsNWidgets(2));
    expect(find.text('Not assigned'), findsNothing);
    await tap(tester, find.text('Recruiter accounts'));
    expect(find.text('ACCOUNTS LIST'), findsOneWidget);
  });

  testWidgets('details: sorting, filters, pages and who screened are asked of the server', (tester) async {
    await open(tester, hr, size: const Size(1500, 2600));
    await tap(tester, find.text('asha@voltare.in').last);
    Map<String, dynamic> last() => api.sent('GET', '/api/admin/hr/applications').last.queryParameters;
    expect(last(), containsPair('screener', 'usr1'));
    await tap(tester, find.text('College').last);
    expect(last(), allOf(containsPair('sort', 'college'), containsPair('order', 'asc')));
    await tap(tester, find.byTooltip('Next page'));
    expect(last(), containsPair('offset', 25));
    await tap(tester, find.text('Screened by them'));
    expect(last(), allOf(containsPair('work', 'screened'), containsPair('offset', 0)));
    await tap(tester, find.text('Candidate 2'));
    final dialog = find.byType(AlertDialog);
    expect(find.descendant(of: dialog, matching: find.text('Needs more practice')), findsOneWidget);
    expect(find.descendant(of: dialog, matching: find.text('Not recorded')), findsAtLeast(4));
    await tap(tester, find.text('Close'));
    await tap(tester, find.text('Human Resources'));
    expect(find.text('Screening overview'), findsWidgets);
  });

  testWidgets('VCI reports: reasons, suggestions and preview, with nothing to type but a search', (tester) async {
    await open(tester, const SingleChildScrollView(child: VciReportsPanel()));
    expect(find.text('Pending Release (1101)'), findsOneWidget);
    expect(find.textContaining('Waiting for the candidate to sign up'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    await tap(tester, find.text('Preview Report').first);
    expect(find.text('Weighted Composite Score'), findsOneWidget);
    expect(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), findsNothing);
    await tap(tester, find.text('Close'));
    await tap(tester, find.text('Identity Conflict (1103)'));
    expect(find.text('No matching candidate'), findsOneWidget);
    await tap(tester, find.text('Suggested matches (1)'));
    expect(find.text('Different cycle'), findsOneWidget);
    await tap(tester, find.text('Has a suggested match (317)'));
    expect(api.sent('GET', '/api/admin/vci/reports').last.queryParameters, allOf(containsPair('suggested', 'true'), containsPair('status', 'identity')));
    await tap(tester, find.text('Check Teable now'));
    expect(find.textContaining('1 released'), findsOneWidget);
  });

  testWidgets('View Only cannot start a check', (tester) async {
    await open(tester, const SingleChildScrollView(child: VciReportsPanel()), level: 'view_only');
    expect(find.text('Preview Report'), findsWidgets);
    expect(find.text('Check Teable now'), findsNothing);
  });
}
