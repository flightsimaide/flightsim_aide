import 'package:flutter/material.dart';

/// The fills of the first-flight and last-flight badges.
///
/// Not status colours: they say which flight of the day a step belongs to, and
/// mean nothing about the aircraft. The text and icon on a fill are black or
/// white, whichever reads better (`readableOn`).
@immutable
class FlightMarkColors extends ThemeExtension<FlightMarkColors> {
  /// Creates the two fills.
  const FlightMarkColors({required this.first, required this.last});

  /// Sunrise coral and slate night, for a dark surface.
  static const FlightMarkColors dark = FlightMarkColors(
    first: Color(0xFFFF8A5B),
    last: Color(0xFF90A4AE),
  );

  /// Sunrise coral and slate night, for a light surface.
  static const FlightMarkColors light = FlightMarkColors(
    first: Color(0xFFE8590C),
    last: Color(0xFF37474F),
  );

  /// The fill of the first-flight badge (morning).
  final Color first;

  /// The fill of the last-flight badge (evening).
  final Color last;

  @override
  FlightMarkColors copyWith({Color? first, Color? last}) =>
      FlightMarkColors(first: first ?? this.first, last: last ?? this.last);

  @override
  FlightMarkColors lerp(ThemeExtension<FlightMarkColors>? other, double t) {
    if (other is! FlightMarkColors) return this;
    return FlightMarkColors(
      first: Color.lerp(first, other.first, t)!,
      last: Color.lerp(last, other.last, t)!,
    );
  }
}
