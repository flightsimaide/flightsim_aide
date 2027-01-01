import 'package:equatable/equatable.dart';

import '../../../domain/models/aircraft/aircraft_identity.dart';
import '../../../domain/models/library/aircraft_category.dart';
import '../../../domain/models/library/manufacturer_lists.dart';
import '../../../domain/use_cases/library/install_candidates.dart';

/// The step of an install the user is on.
enum InstallStep {
  /// Nothing is being installed.
  none,

  /// Asking the simulator which aircraft it has.
  loading,

  /// Ticking the aircraft to install.
  pick,

  /// Checking how several picks will be filed.
  review,

  /// Asking whether to replace installed checklists of the same name.
  replace,

  /// "Use this checklist?"
  ask,

  /// Choosing the category.
  category,

  /// Choosing the manufacturer.
  manufacturer,

  /// Confirming the name.
  name,

  /// Fetching and storing.
  saving,

  /// It did not work.
  failed,
}

/// An install under way.
class InstallState extends Equatable {
  /// Creates a state.
  const InstallState({
    this.step = InstallStep.none,
    this.aircraft,
    this.simulator = '',
    this.category,
    this.manufacturer,
    this.otherManufacturer = '',
    this.guessed = '',
    this.name = '',
    this.error = '',
    this.fromList = false,
    this.candidates = const [],
    this.picked = const {},
    this.editing,
    this.files = const {},
    this.clashes = const [],
    this.fromPicker = false,
    this.lists = const ManufacturerLists(),
  });

  /// The step shown.
  final InstallStep step;

  /// The simulator's aircraft being installed.
  final AircraftIdentity? aircraft;

  /// The simulator's name, for the question.
  final String simulator;

  /// The chosen category, or null while none is.
  final AircraftCategory? category;

  /// The chosen manufacturer; null while none is, empty for "Other".
  final String? manufacturer;

  /// What is typed under "Other".
  final String otherManufacturer;

  /// The manufacturer guessed at the start; offered even when not listed.
  final String guessed;

  /// The aircraft's name, as typed.
  final String name;

  /// Why it failed.
  final String error;

  /// Whether the install started from the list of the simulator's aircraft.
  final bool fromList;

  /// The aircraft that can be ticked.
  final List<InstallCandidate> candidates;

  /// The ticked aircraft, by path.
  final Set<String> picked;

  /// The path of the pick being changed from the review, or null.
  final String? editing;

  /// The text of each picked file, by candidate path; empty unless importing.
  final Map<String, String> files;

  /// Whether the picks are files of the device.
  bool get fromFile => files.isNotEmpty;

  /// Whether the files were chosen in the device's file picker, so that Back
  /// can open it again.
  final bool fromPicker;

  /// The manufacturers there are to choose from.
  final ManufacturerLists lists;

  /// The titles a replacement would overwrite.
  final List<String> clashes;

  /// The picks that would end up under one title, by path.
  Set<String> get sameTitle {
    final byTitle = <String, List<String>>{};
    for (final c in chosen) {
      byTitle
          .putIfAbsent('${c.manufacturer} ${c.name}'.toLowerCase(), () => [])
          .add(c.path);
    }
    return fromFile
        ? {
            for (final paths in byTitle.values)
              if (paths.length > 1) ...paths,
          }
        : const {};
  }

  /// The ticked candidates, in the list's order.
  List<InstallCandidate> get chosen => [
    for (final c in candidates)
      if (picked.contains(c.path)) c,
  ];

  /// The manufacturers to choose from, without "Other".
  List<String> get manufacturers => {
    if (category case final chosen?) ...lists.of(chosen),
    if (guessed.isNotEmpty) guessed,
  }.toList();

  /// The manufacturer that would be stored.
  String get chosenManufacturer {
    final chosen = manufacturer;
    return chosen == null || chosen.isEmpty ? otherManufacturer.trim() : chosen;
  }

  /// Whether there is a step before this one.
  bool get canGoBack => switch (step) {
    InstallStep.category =>
      editing != null || (fromList && (candidates.length > 1 || fromPicker)),
    InstallStep.manufacturer || InstallStep.name || InstallStep.review => true,
    InstallStep.pick => fromPicker,
    _ => false,
  };

  /// Whether the step can be left.
  bool get canContinue => switch (step) {
    InstallStep.category => category != null,
    InstallStep.manufacturer =>
      manufacturer != null && chosenManufacturer.isNotEmpty,
    InstallStep.name => name.trim().isNotEmpty,
    InstallStep.pick => picked.isNotEmpty,
    InstallStep.review =>
      picked.isNotEmpty &&
          chosen.every((c) => c.isComplete) &&
          sameTitle.isEmpty,
    InstallStep.replace => true,
    _ => false,
  };

  /// A copy with the given fields.
  InstallState copyWith({
    InstallStep? step,
    AircraftCategory? category,
    String? manufacturer,
    String? otherManufacturer,
    String? name,
    String? error,
    List<InstallCandidate>? candidates,
    Set<String>? picked,
  }) => InstallState(
    step: step ?? this.step,
    aircraft: aircraft,
    simulator: simulator,
    category: category ?? this.category,
    manufacturer: manufacturer ?? this.manufacturer,
    otherManufacturer: otherManufacturer ?? this.otherManufacturer,
    guessed: guessed,
    name: name ?? this.name,
    error: error ?? this.error,
    fromList: fromList,
    candidates: candidates ?? this.candidates,
    picked: picked ?? this.picked,
    editing: editing,
    files: files,
    clashes: clashes,
    fromPicker: fromPicker,
    lists: lists,
  );

  /// A copy choosing from [lists].
  InstallState withLists(ManufacturerLists lists) => InstallState(
    step: step,
    aircraft: aircraft,
    simulator: simulator,
    category: category,
    manufacturer: manufacturer,
    otherManufacturer: otherManufacturer,
    guessed: guessed,
    name: name,
    error: error,
    fromList: fromList,
    candidates: candidates,
    picked: picked,
    editing: editing,
    files: files,
    clashes: clashes,
    fromPicker: fromPicker,
    lists: lists,
  );

  @override
  List<Object?> get props => [
    step,
    aircraft,
    simulator,
    category,
    manufacturer,
    otherManufacturer,
    guessed,
    name,
    error,
    fromList,
    candidates,
    picked,
    editing,
    files,
    clashes,
    fromPicker,
    lists,
  ];
}
