import 'package:flightsim_aide/data/repositories/settings/settings_repository_impl.dart';
import 'package:flightsim_aide/domain/models/settings/user_options.dart';
import 'package:flightsim_aide/domain/models/voice/fo_level.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../testing/fakes/services/in_memory_preferences_service.dart';

// The first officer's level (D-132): off by default, kept, read back.
// AC-61

void main() {
  late InMemoryPreferencesService prefs;
  late SettingsRepositoryImpl repo;

  setUp(() {
    prefs = InMemoryPreferencesService();
    repo = SettingsRepositoryImpl(preferences: prefs);
  });

  test('off by default', () {
    expect(repo.options.firstOfficer, FoLevel.off);
  });

  test('the level is kept and read back', () async {
    await repo.update((o) => o.set(UserOptions.firstOfficerOption, 3));
    expect(prefs.values['first_officer_level'], '3');
    final again = SettingsRepositoryImpl(preferences: prefs);
    await again.loadOptions();
    expect(again.options.firstOfficer, FoLevel.assist);
  });

  test('a stored value out of range stays a level', () async {
    prefs.values['first_officer_level'] = '9';
    await repo.loadOptions();
    expect(repo.options.firstOfficer, isIn(FoLevel.values));
  });
}
