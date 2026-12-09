import 'package:flightsim_aide/ui/checklist_list/widgets/checklist_progress_marker.dart';
import 'package:flightsim_aide/ui/core/themes/app_theme.dart';
import 'package:flightsim_aide/ui/core/themes/status_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (la > lb ? la + 0.05 : lb + 0.05) / (la > lb ? lb + 0.05 : la + 0.05);
}

Future<void> _pump(
  WidgetTester tester,
  ChecklistProgressLevel level, {
  ThemeData? theme,
}) => tester.pumpWidget(
  MaterialApp(
    theme: theme ?? AppTheme.light,
    home: Scaffold(body: ChecklistProgressMarker(level: level)),
  ),
);

BoxDecoration _decoration(WidgetTester tester) =>
    tester
            .widget<Container>(
              find.descendant(
                of: find.byType(ChecklistProgressMarker),
                matching: find.byType(Container),
              ),
            )
            .decoration!
        as BoxDecoration;

void main() {
  group('progressLevel', () {
    test('nothing ticked is none', () {
      expect(
        progressLevel(done: 0, isComplete: false),
        ChecklistProgressLevel.none,
      );
    });

    test('some ticked is partial', () {
      expect(
        progressLevel(done: 3, isComplete: false),
        ChecklistProgressLevel.partial,
      );
    });

    test('all ticked is complete', () {
      expect(
        progressLevel(done: 9, isComplete: true),
        ChecklistProgressLevel.complete,
      );
    });
  });

  group('ChecklistProgressMarker', () {
    testWidgets('none is an empty ring with no check', (tester) async {
      await _pump(tester, ChecklistProgressLevel.none);
      expect(_decoration(tester).color, isNull);
      expect(_decoration(tester).border, isNotNull);
      expect(find.byIcon(Icons.check), findsNothing);
    });

    for (final (name, theme) in [
      ('light', AppTheme.light),
      ('dark', AppTheme.dark),
    ]) {
      testWidgets('$name partial is a yellow circle with an exclamation mark', (
        tester,
      ) async {
        await _pump(tester, ChecklistProgressLevel.partial, theme: theme);
        final colours = theme.extension<StatusColors>()!;
        expect(_decoration(tester).color, colours.cautionBackground);
        expect(find.byIcon(Icons.priority_high), findsOneWidget);
        expect(find.byIcon(Icons.check), findsNothing);
      });

      testWidgets('$name complete is a green circle with a check', (
        tester,
      ) async {
        await _pump(tester, ChecklistProgressLevel.complete, theme: theme);
        final colours = theme.extension<StatusColors>()!;
        expect(_decoration(tester).color, colours.success);
        expect(find.byIcon(Icons.check), findsOneWidget);
      });

      for (final level in [
        ChecklistProgressLevel.partial,
        ChecklistProgressLevel.complete,
      ]) {
        testWidgets('$name $level: the mark is readable on the fill', (
          tester,
        ) async {
          await _pump(tester, level, theme: theme);
          final fill = _decoration(tester).color!;
          final mark = tester.widget<Icon>(find.byType(Icon)).color!;
          expect(_contrast(mark, fill), greaterThanOrEqualTo(4.5));
        });
      }
    }
  });
}
