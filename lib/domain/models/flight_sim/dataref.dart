import 'package:equatable/equatable.dart';

/// A named number in the simulator: a dataref, one element of an array
/// dataref, or one bit of one byte of a byte dataref (`name[3].1`). Immutable.
class Dataref extends Equatable {
  /// A scalar dataref, or element [index] (zero-based) of an array dataref.
  const Dataref(this.name, [this.index, this.bit])
    : assert(index == null || index >= 0),
      assert(bit == null || (index != null && bit >= 0 && bit <= 7));

  /// Reads `name`, `name[n]` or `name[n].b`; null when the text has any other
  /// bracket use.
  /// The one place that turns wire text into a [Dataref] (`PROTOCOL.md` 9).
  static Dataref? tryParse(String wireName) {
    final text = wireName.trim();
    if (text.isEmpty) return null;
    final open = text.indexOf('[');
    final close = text.indexOf(']');
    if (open < 0 && close < 0) return Dataref(text);
    if (open <= 0 || close < open) return null;
    // After the `]` only an optional `.b`, one digit 0 to 7 (a bit).
    int? bit;
    if (close != text.length - 1) {
      final tail = text.substring(close + 1);
      if (!RegExp(r'^\.[0-7]$').hasMatch(tail)) return null;
      bit = int.parse(tail.substring(1));
    }
    final digits = text.substring(open + 1, close);
    if (digits.isEmpty ||
        digits.length > 6 ||
        !RegExp(r'^[0-9]+$').hasMatch(digits)) {
      return null;
    }
    final base = text.substring(0, open).trim();
    if (base.isEmpty || base.contains('[') || base.contains(']')) return null;
    return Dataref(base, int.parse(digits), bit);
  }

  /// The dataref name without any index.
  final String name;

  /// The array element, or null for a scalar.
  final int? index;

  /// The bit, 0 (the lowest) to 7, of the byte [index] of a byte dataref, or
  /// null when the whole element is meant.
  final int? bit;

  /// The name as it goes on the wire: `name`, `name[index]` or
  /// `name[index].bit`.
  String get wireName => index == null
      ? name
      : bit == null
      ? '$name[$index]'
      : '$name[$index].$bit';

  @override
  List<Object?> get props => [name, index, bit];

  @override
  String toString() => wireName;
}
