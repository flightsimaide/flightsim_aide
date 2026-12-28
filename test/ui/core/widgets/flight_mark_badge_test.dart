import 'package:flightsim_aide/domain/models/checklist/flight_mark.dart';
import 'package:flightsim_aide/ui/core/themes/app_theme.dart';
import 'package:flightsim_aide/ui/core/widgets/flight_mark_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (la > lb ? la + 0.05 : lb + 0.05) / (la > lb ? lb + 0.05 : la + 0.05);
}

void main() {
  for (final (name, theme) in [
    ('light', AppTheme.light),
    ('dark', AppTheme.dark),
  ]) {
    for (final (mark, word, icon) in [
      (FlightMark.first, 'First', Icons.wb_twilight),
      (FlightMark.last, 'Last', Icons.bedtime),
    ]) {
      testWidgets('$name $mark: icon and text are readable on the fill', (
        tester,
      ) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(body: FlightMarkBadge(mark: mark)),
          ),
        );
        final fill =
            (tester
                        .widget<DecoratedBox>(find.byType(DecoratedBox).first)
                        .decoration
                    as BoxDecoration)
                .color!;
        expect(find.text('Flight'), findsOneWidget);
        final text = tester.widget<Text>(find.text(word)).style!.color!;
        expect(_contrast(text, fill), greaterThanOrEqualTo(4.5));
        final glyph = tester.widget<Icon>(find.byType(Icon));
        expect(glyph.icon, icon);
        expect(_contrast(glyph.color!, fill), greaterThanOrEqualTo(4.5));
      });
    }
  }

  testWidgets('the badge is only as wide as its content', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: FlightMarkBadge(mark: FlightMark.first),
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byType(FlightMarkBadge)).width, lessThan(90));
  });
}
