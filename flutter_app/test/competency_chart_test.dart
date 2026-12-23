import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:voltare_app/screens/competency_chart.dart';

void main() {
  testWidgets('tap advances radar selection using unrounded Teable marks', (tester) async {
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:CompetencyChart(
      'Profile', ['Skills','Academic','Projects','Experience','Role Fit'],
      {'Skills':8.75,'Academic':8.5,'Projects':5.5,'Experience':6,'Role Fit':6.17},scale:2))));
    await tester.pumpAndSettle();
    expect(find.textContaining('17.50 / 20'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('Profile')));
    await tester.pumpAndSettle();
    expect(find.textContaining('17.00 / 20'), findsOneWidget);
  });
}
