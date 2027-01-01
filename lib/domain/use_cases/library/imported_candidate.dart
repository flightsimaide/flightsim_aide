import '../../models/aircraft/aircraft_identity.dart';
import '../../models/library/imported_checklist.dart';
import '../../models/library/manufacturer_lists.dart';
import 'checklist_header.dart';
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

/// The aircraft name a download page's title suggests: the title without the
/// site's and the section's names at its end.
String nameFromTitle(String title) => title
    .split(RegExp(r'\s+[-|–]\s+'))
    .takeWhile(
      (part) => !RegExp(
        r'x-?plane\.org|xchecklist',
        caseSensitive: false,
      ).hasMatch(part),
    )
    .join(' - ')
    .trim();

/// [file] as something to file in the library. The maker is looked for in the
/// comments at its top, its name, the title of the page it was downloaded from
/// and then its headings and text lines; the first that names one also names
/// the aircraft. What none says is left for the user. It belongs to no
/// simulator aircraft; [InstallCandidate.path] only tells the picks apart.
InstallCandidate importedCandidate(
  ImportedChecklist file, [
  ManufacturerLists lists = const ManufacturerLists(),
]) {
  final fromFile = nameFromFile(file.fileName);
  final fromTitle = nameFromTitle(file.title);
  final comments = readChecklistHeader(file.text, lists);
  // Read one at a time: a later source is only needed when none before spoke.
  final sources = <ChecklistHeader Function()>[
    () => comments,
    () => findMaker([fromFile], lists),
    () => findMaker([fromTitle], lists),
    () => readChecklistText(file.text, lists),
  ];
  final found = sources
      .map((read) => read())
      .firstWhere(
        (header) => header.manufacturer.isNotEmpty,
        orElse: ChecklistHeader.new,
      );
  final name = [
    found.name,
    comments.name,
    fromFile,
    fromTitle,
  ].firstWhere((n) => n.isNotEmpty, orElse: () => '');
  return InstallCandidate(
    aircraft: AircraftIdentity(
      icao: '',
      description: file.fileName,
      aircraftPath: file.fileName,
      name: fromFile.isNotEmpty ? fromFile : fromTitle,
    ),
    category: lists.onlyCategoryOf(found.manufacturer),
    manufacturer: found.manufacturer,
    name: name,
  );
}
