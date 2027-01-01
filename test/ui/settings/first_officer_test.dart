import 'package:bloc_test/bloc_test.dart';
import 'package:flightsim_aide/data/repositories/settings/settings_repository.dart';
import 'package:flightsim_aide/domain/models/settings/user_options.dart';
import 'package:flightsim_aide/domain/models/voice/fo_level.dart';
import 'package:flightsim_aide/ui/settings/cubit/first_officer_cubit.dart';
import 'package:flightsim_aide/ui/settings/widgets/first_officer_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../testing/fakes/repositories/fake_settings_repository.dart';

// The First Officer page and its cubit (D-132).
// AC-61

void main() {
  late FakeSettingsRepository settings;

  setUp(() => settings = FakeSettingsRepository());

  group('FirstOfficerCubit', () {
    test('starts off', () {
      expect(FirstOfficerCubit(settings: settings).state, FoLevel.off);
    });

    blocTest<FirstOfficerCubit, FoLevel>(
      'a chosen level is kept and emitted',
      build: () => FirstOfficerCubit(settings: settings),
      act: (c) => c.setLevel(FoLevel.assist),
      expect: () => [FoLevel.assist],
      verify: (_) => expect(settings.options.firstOfficer, FoLevel.assist),
    );

    blocTest<FirstOfficerCubit, FoLevel>(
      'follows a change made elsewhere',
      build: () => FirstOfficerCubit(settings: settings),
      act: (_) =>
          settings.update((o) => o.set(UserOptions.firstOfficerOption, 1)),
      expect: () => [FoLevel.monitor],
    );
  });

  testWidgets('the page offers every level and keeps a tap', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryProvider<SettingsRepository>.value(
          value: settings,
          child: const FirstOfficerScreen(),
        ),
      ),
    );
    for (final level in FoLevel.values) {
      expect(find.byKey(Key('fo-level-${level.name}')), findsOneWidget);
    }
    await tester.tap(find.byKey(const Key('fo-level-full')));
    await tester.pump();
    expect(settings.options.firstOfficer, FoLevel.full);
  });
}
