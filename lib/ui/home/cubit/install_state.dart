import 'package:equatable/equatable.dart';

import '../../../domain/models/aircraft/aircraft_identity.dart';
import '../../../domain/models/library/aircraft_category.dart';

/// The step of an install the user is on.
enum InstallStep {
  /// Nothing is being installed.
  none,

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

  /// The manufacturers to choose from, without "Other".
  List<String> get manufacturers =>
      {...?category?.manufacturers, if (guessed.isNotEmpty) guessed}.toList();

  /// The manufacturer that would be stored.
  String get chosenManufacturer {
    final chosen = manufacturer;
    return chosen == null || chosen.isEmpty ? otherManufacturer.trim() : chosen;
  }

  /// Whether the step can be left.
  bool get canContinue => switch (step) {
    InstallStep.category => category != null,
    InstallStep.manufacturer =>
      manufacturer != null && chosenManufacturer.isNotEmpty,
    InstallStep.name => name.trim().isNotEmpty,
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
  ];
}
