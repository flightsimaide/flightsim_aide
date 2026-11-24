import 'package:bloc_test/bloc_test.dart';
import 'package:flightsim_aide/data/repositories/checklist/checklist_choice_repository.dart';
import 'package:flightsim_aide/domain/models/aircraft/checklist_choices.dart';
import 'package:flightsim_aide/ui/connection/cubit/checklist_choice_cubit.dart';
import 'package:flightsim_aide/ui/connection/widgets/checklist_choice_dialog.dart';
import 'package:flightsim_aide/utils/app_exception.dart';
import 'package:flightsim_aide/utils/result.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _Repository extends Mock implements ChecklistChoiceRepository {}

const _choices = ChecklistChoices(names: ['alpha', 'beta'], title: 'Plane X');

void main() {
  late _Repository repository;

  setUp(() {
    repository = _Repository();
  });

  group('ChecklistChoiceCubit', () {
    blocTest<ChecklistChoiceCubit, ChecklistChoiceState>(
      'load shows the list',
      setUp: () =>
          when(() => repository.choices())
              .thenAnswer((_) async => const Ok(_choices)),
      build: () => ChecklistChoiceCubit(repository),
      act: (cubit) => cubit.load(),
      expect: () => [const ChoiceLoading(), const ChoiceReady(_choices)],
    );

    blocTest<ChecklistChoiceCubit, ChecklistChoiceState>(
      'a list that cannot be fetched says so and can be asked again',
      setUp: () =>
          when(() => repository.choices())
              .thenAnswer((_) async => Error(PluginUnreachable())),
      build: () => ChecklistChoiceCubit(repository),
      act: (cubit) => cubit.load(),
      expect: () => [
        const ChoiceLoading(),
        const ChoiceFailed('The simulator is not answering. Try again.'),
      ],
    );

    blocTest<ChecklistChoiceCubit, ChecklistChoiceState>(
      'a pick is saved, then the dialog may close',
      setUp: () {
        when(() => repository.choices())
            .thenAnswer((_) async => const Ok(_choices));
        when(() => repository.choose('beta'))
            .thenAnswer((_) async => const Ok(null));
      },
      build: () => ChecklistChoiceCubit(repository),
      act: (cubit) async {
        await cubit.load();
        await cubit.choose('beta');
      },
      expect: () => [
        const ChoiceLoading(),
        const ChoiceReady(_choices),
        const ChoiceSaving(_choices, 'beta'),
        const ChoiceSaved(),
      ],
    );

    blocTest<ChecklistChoiceCubit, ChecklistChoiceState>(
      'a pick that fails goes back to the list with a message',
      setUp: () {
        when(() => repository.choices())
            .thenAnswer((_) async => const Ok(_choices));
        when(
          () => repository.choose(any()),
        ).thenAnswer((_) async => Error(ProtocolError('HTTP 409 no_aircraft')));
      },
      build: () => ChecklistChoiceCubit(repository),
      act: (cubit) async {
        await cubit.load();
        await cubit.choose('alpha');
      },
      expect: () => [
        const ChoiceLoading(),
        const ChoiceReady(_choices),
        const ChoiceSaving(_choices, 'alpha'),
        const ChoiceFailed(
          'The checklist could not be saved. Try again.',
          choices: _choices,
        ),
      ],
    );

    blocTest<ChecklistChoiceCubit, ChecklistChoiceState>(
      'a pick before the list is here does nothing',
      build: () => ChecklistChoiceCubit(repository),
      act: (cubit) => cubit.choose('alpha'),
      expect: () => <ChecklistChoiceState>[],
      verify: (_) => verifyNever(() => repository.choose(any())),
    );
  });

  group('ChecklistChoiceDialog', () {
    Future<void> open(WidgetTester tester) async {
      await tester.pumpWidget(
        RepositoryProvider<ChecklistChoiceRepository>.value(
          value: repository,
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showChecklistChoiceDialog(context),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('lists the checklists and saves the one tapped', (
      tester,
    ) async {
      when(() => repository.choices())
          .thenAnswer((_) async => const Ok(_choices));
      when(() => repository.choose('beta'))
          .thenAnswer((_) async => const Ok(null));
      await open(tester);
      expect(find.text(checklistChoiceTitle), findsOneWidget);
      expect(
        find.text(
          'No checklist match for Plane X.\n'
          'Available checklists in flightsimaide-checklists:',
        ),
        findsOneWidget,
      );
      expect(find.text('alpha'), findsOneWidget);
      await tester.tap(find.byKey(const Key('choice-beta')));
      await tester.pumpAndSettle();
      // A warning comes first; nothing is saved until Continue.
      expect(find.text(checklistChoiceWarningTitle), findsOneWidget);
      expect(find.text(checklistChoiceWarning), findsOneWidget);
      verifyNever(() => repository.choose(any()));
      await tester.tap(find.text(checklistChoiceContinue));
      await tester.pumpAndSettle();
      verify(() => repository.choose('beta')).called(1);
      expect(find.text(checklistChoiceTitle), findsNothing);
    });

    testWidgets('Cancel in the warning saves nothing and keeps the list', (
      tester,
    ) async {
      when(() => repository.choices())
          .thenAnswer((_) async => const Ok(_choices));
      await open(tester);
      await tester.tap(find.byKey(const Key('choice-beta')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog).last,
          matching: find.text(checklistChoiceCancel),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(checklistChoiceWarningTitle), findsNothing);
      expect(find.text(checklistChoiceTitle), findsOneWidget);
      verifyNever(() => repository.choose(any()));
    });

    testWidgets('the title is centred, the list is boxes with a chevron', (
      tester,
    ) async {
      when(() => repository.choices())
          .thenAnswer((_) async => const Ok(_choices));
      await open(tester);
      final title = tester.widget<Text>(find.text(checklistChoiceTitle));
      expect(title.textAlign, TextAlign.center);
      expect(title.style?.fontWeight, FontWeight.bold);
      expect(find.byIcon(Icons.chevron_right), findsNWidgets(2));
    });

    testWidgets('the folder is shown when the companion names it', (
      tester,
    ) async {
      when(() => repository.choices()).thenAnswer(
        (_) async => const Ok(
          ChecklistChoices(
            names: ['alpha'],
            title: 'Plane X',
            folder: r'C:\Sim\flightsimaide-checklists\checklists',
          ),
        ),
      );
      await open(tester);
      expect(
        find.text(
          'No checklist match for Plane X.\n'
          r'Available checklists in C:\Sim\flightsimaide-checklists\checklists:',
        ),
        findsOneWidget,
      );
    });

    testWidgets('Cancel closes it without a pick', (tester) async {
      when(() => repository.choices())
          .thenAnswer((_) async => const Ok(_choices));
      await open(tester);
      expect(
        find.widgetWithText(OutlinedButton, checklistChoiceCancel),
        findsOneWidget,
      );
      await tester.tap(find.text(checklistChoiceCancel));
      await tester.pumpAndSettle();
      expect(find.text(checklistChoiceTitle), findsNothing);
      verifyNever(() => repository.choose(any()));
    });

    testWidgets('a failed list offers Retry', (tester) async {
      var calls = 0;
      when(() => repository.choices()).thenAnswer((_) async {
        calls++;
        return calls == 1 ? Error(PluginUnreachable()) : const Ok(_choices);
      });
      await open(tester);
      expect(
        find.text('The simulator is not answering. Try again.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('alpha'), findsOneWidget);
    });

    testWidgets('says so when no checklist exists', (tester) async {
      when(() => repository.choices()).thenAnswer(
        (_) async => const Ok(ChecklistChoices(names: [], title: '')),
      );
      await open(tester);
      expect(
        find.text('There are no checklists to choose from.'),
        findsOneWidget,
      );
    });
  });
}
