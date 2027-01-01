import 'package:flightsim_aide/data/repositories/library/checklist_library_repository.dart';
import 'package:flightsim_aide/domain/models/library/aircraft_category.dart';
import 'package:flightsim_aide/ui/settings/widgets/manufacturers_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../testing/fakes/repositories/fake_checklist_library_repository.dart';

void main() {
  testWidgets(
    'a name is added, renamed and removed; built-in ones are locked',
    (tester) async {
      final library = FakeChecklistLibraryRepository();
      await tester.pumpWidget(
        RepositoryProvider<ChecklistLibraryRepository>.value(
          value: library,
          child: const MaterialApp(home: ManufacturersScreen()),
        ),
      );
      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.byKey(const Key('makers-experimental')));
      expect(find.byIcon(Icons.lock_outline), findsWidgets);
      expect(find.byIcon(Icons.delete_outline), findsNothing);

      await tap(find.byKey(const Key('makers-add-experimental')));
      await tester.enterText(find.byKey(const Key('makers-name')), 'Sonex');
      await tap(find.byKey(const Key('makers-save')));
      expect(
        library.lists.of(AircraftCategory.experimental),
        contains('Sonex'),
      );

      await tap(find.byTooltip('Rename Sonex'));
      await tester.enterText(find.byKey(const Key('makers-name')), 'Sonex LLC');
      await tap(find.byKey(const Key('makers-save')));
      expect(find.text('Sonex LLC'), findsOneWidget);

      await tap(find.byTooltip('Remove Sonex LLC'));
      expect(find.text('Sonex LLC'), findsNothing);
    },
  );
}
