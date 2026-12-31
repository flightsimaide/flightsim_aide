import 'package:flightsim_aide/domain/models/aircraft/aircraft_identity.dart';
import 'package:flightsim_aide/domain/models/library/aircraft_category.dart';
import 'package:flightsim_aide/domain/use_cases/library/guess_aircraft.dart';
import 'package:flutter_test/flutter_test.dart';

AircraftIdentity _aircraft({
  String description = '',
  String name = '',
  String manufacturer = '',
  Set<AircraftCategory> categories = const {},
}) => AircraftIdentity(
  icao: '',
  description: description,
  aircraftPath: 'a.acf',
  name: name,
  manufacturer: manufacturer,
  categories: categories,
);

void main() {
  test('takes what the aircraft file says', () {
    expect(
      guessAircraft(
        _aircraft(
          description: 'Challenger 650 published by X-Aviation',
          name: 'Challenger 650',
          manufacturer: 'Bombardier',
          categories: {AircraftCategory.generalAviation},
        ),
      ),
      const AircraftGuess(
        category: AircraftCategory.generalAviation,
        manufacturer: 'Bombardier',
        name: 'Challenger 650',
      ),
    );
  });

  test('the more telling flag wins, and the name loses its maker', () {
    final guess = guessAircraft(
      _aircraft(
        name: 'Lancair Evolution',
        manufacturer: 'lancair',
        categories: {
          AircraftCategory.generalAviation,
          AircraftCategory.experimental,
        },
      ),
    );
    expect(guess.category, AircraftCategory.experimental);
    expect(guess.manufacturer, 'Lancair');
    expect(guess.name, 'Evolution');
  });

  test('a short maker name is spelt as listed', () {
    final guess = guessAircraft(
      _aircraft(
        manufacturer: 'Diamond',
        categories: {AircraftCategory.generalAviation},
      ),
    );
    expect(guess.manufacturer, 'Diamond Aircraft');
  });

  test('without the file, a listed maker in the description is found', () {
    final guess = guessAircraft(_aircraft(description: 'Pilatus PC-12/47'));
    expect(guess.manufacturer, 'Pilatus');
    expect(guess.name, 'PC-12/47');
    expect(guess.category, isNull);
  });

  test('nothing known gives nothing but the name', () {
    final guess = guessAircraft(_aircraft(description: 'Homebuilt'));
    expect(guess, const AircraftGuess(name: 'Homebuilt'));
  });
}
