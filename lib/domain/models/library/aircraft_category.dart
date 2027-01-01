/// The groups the home page sorts checklists into. They follow X-Plane's own
/// aircraft categories (`sim/aircraft2/metadata/is_*`); [other] takes what
/// fits none of them. An aircraft can be in more than one.
enum AircraftCategory {
  /// X-Plane's `is_airliner`.
  airliner('Airliner', [
    'Airbus',
    'ATR',
    'Boeing',
    'COMAC',
    'De Havilland Canada',
    'Embraer',
    'United Aircraft Corporation',
  ]),

  /// X-Plane's `is_general_aviation`, business jets included.
  generalAviation('General Aviation', [
    'Beechcraft',
    'Bombardier',
    'Cessna',
    'Cirrus',
    'Daher',
    'Dassault Aviation',
    'De Havilland',
    'Diamond Aircraft',
    'Embraer',
    'Gulfstream',
    'Honda Aircraft',
    'Mooney',
    'Pilatus',
    'Piper',
    'Tecnam',
    'Textron Aviation',
  ]),

  /// X-Plane's `is_military`.
  military('Military', [
    'Airbus Defence and Space',
    'BAE Systems',
    'Boeing',
    'Dassault Aviation',
    'Gulfstream',
    'L3Harris',
    'Lockheed Martin',
    'Northrop Grumman',
  ]),

  /// X-Plane's `is_experimental`.
  experimental('Experimental', [
    'Lancair',
    'Rans Designs',
    'Scaled Composites',
    "Van's Aircraft",
    'Zenith Aircraft',
  ]),

  /// X-Plane's `is_ultralight`.
  ultralight('Ultralight', [
    'BRM Aero',
    'CubCrafters',
    'Flight Design',
    'Icon Aircraft',
    'Pipistrel',
  ]),

  /// X-Plane's `is_helicopter`.
  helicopter('Helicopter', [
    'Airbus Helicopters',
    'Bell Textron',
    'Leonardo Helicopters',
    'Robinson Helicopter',
    'Sikorsky',
  ]),

  /// X-Plane's `is_glider`.
  glider('Glider', []),

  /// Everything else.
  other('Other', []);

  const AircraftCategory(this.label, this.manufacturers);

  /// The name shown.
  final String label;

  /// The manufacturers always shown in this category, in order.
  final List<String> manufacturers;
}
