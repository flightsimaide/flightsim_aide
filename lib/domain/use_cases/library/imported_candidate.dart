import '../../models/aircraft/aircraft_identity.dart';
import '../../models/library/imported_checklist.dart';
import 'guess_aircraft.dart';
import 'install_candidates.dart';

/// The aircraft name a checklist file's name suggests, such as `Cessna 172SP`
/// for `Cessna_172SP_clist.txt`. A bare `clist.txt` takes the name of its folder
/// in the zip, and alone suggests nothing.
String nameFromFile(String fileName) {
  final parts = fileName.split(RegExp(r'[/\\]'));
  String clean(String part) => part
      .replaceFirst(RegExp(r'\.txt$', caseSensitive: false), '')
      .replaceFirst(RegExp(r'(^|[_ -])clist$', caseSensitive: false), '')
      .replaceAll(RegExp(r'[_ ]+'), ' ')
      .trim();
  final own = clean(parts.last);
  if (own.isNotEmpty || parts.length < 2) return own;
  return clean(parts[parts.length - 2]);
}

/// [file] as something to file in the library. It belongs to no simulator
/// aircraft; [InstallCandidate.path] only tells the picks apart.
InstallCandidate importedCandidate(ImportedChecklist file) {
  final aircraft = AircraftIdentity(
    icao: '',
    description: file.fileName,
    aircraftPath: file.fileName,
    name: nameFromFile(file.fileName),
  );
  final guess = guessAircraft(aircraft);
  return InstallCandidate(
    aircraft: aircraft,
    category: guess.category,
    manufacturer: guess.manufacturer,
    // With no name in the file's name, nothing is guessed.
    name: aircraft.name.isEmpty ? '' : guess.name,
  );
}
