import 'package:flightsim_aide/ui/home/widgets/checklist_library_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester tester) => tester.pumpWidget(
  const MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(child: ChecklistLibrarySection()),
    ),
  ),
);

void main() {
  testWidgets('offers the three ways to add a checklist', (tester) async {
    await _pump(tester);
    expect(find.byKey(const Key('library-add-web')), findsOneWidget);
    expect(find.byKey(const Key('library-add-sim')), findsOneWidget);
    expect(find.byKey(const Key('library-add-file')), findsOneWidget);
  });

  testWidgets('removes an entry only after a confirmation', (tester) async {
    await _pump(tester);
    await tester.tap(find.byTooltip('Remove Example trainer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Example trainer'), findsOneWidget);
    await tester.tap(find.byTooltip('Remove Example trainer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(find.text('Example trainer'), findsNothing);
  });
}
