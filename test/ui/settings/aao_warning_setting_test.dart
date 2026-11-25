import 'package:flightsim_aide/data/repositories/settings/settings_repository.dart';
import 'package:flightsim_aide/domain/models/settings/user_options.dart';
import 'package:flightsim_aide/ui/settings/widgets/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../testing/fakes/repositories/fake_settings_repository.dart';

void main() {
  test('the AAO warning is on by default', () {
    expect(UserOptions.defaults.aaoWarning, isTrue);
    expect(
      UserOptions.defaults.set(UserOptions.aaoWarningOption, false).aaoWarning,
      isFalse,
    );
  });

  test('the choice is stored and read back', () async {
    final settings = FakeSettingsRepository();
    await settings.update((o) => o.set(UserOptions.aaoWarningOption, false));
    expect(settings.options.aaoWarning, isFalse);
    await settings.loadOptions();
    expect(settings.options.aaoWarning, isFalse);
  });

  testWidgets('the Settings switch turns the warning off and on', (
    tester,
  ) async {
    final settings = FakeSettingsRepository();
    await tester.pumpWidget(
      RepositoryProvider<SettingsRepository>.value(
        value: settings,
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    final tile = find.byKey(const Key('settings-aao-warning'));
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(settings.options.aaoWarning, isFalse);
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(settings.options.aaoWarning, isTrue);
  });
}
