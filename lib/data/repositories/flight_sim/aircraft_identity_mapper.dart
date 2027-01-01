import '../../../domain/models/aircraft/aircraft_identity.dart';
import '../../../domain/models/library/aircraft_category.dart';
import '../../services/flight_sim/model/raw_aircraft_info.dart';

// The words of `plugin/PROTOCOL.md` section 4; another one is ignored.
const _categories = {
  'airliner': AircraftCategory.airliner,
  'general_aviation': AircraftCategory.generalAviation,
  'military': AircraftCategory.military,
  'experimental': AircraftCategory.experimental,
  'ultralight': AircraftCategory.ultralight,
  'helicopter': AircraftCategory.helicopter,
  'glider': AircraftCategory.glider,
};

/// The domain identity of what the plugin said about an aircraft.
AircraftIdentity aircraftIdentity(RawAircraftInfo a, {int? generation}) =>
    AircraftIdentity(
      icao: a.icao,
      description: a.description,
      aircraftPath: a.aircraftPath,
      checklistModified: a.checklistModified,
      checklistSize: a.checklistSize,
      checklistPath: a.checklistPath,
      generation: generation,
      choiceNeeded: a.choiceNeeded,
      name: a.name,
      manufacturer: a.manufacturer,
      developer: a.developer,
      categories: {for (final word in a.categories) ?_categories[word]},
    );
