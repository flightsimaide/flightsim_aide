import 'package:flightsim_aide/ui/checklist_detail/widgets/checklist_item_tile.dart';
import 'package:flutter_test/flutter_test.dart';

/// The tick area (the circle) of the check row whose text is [text]. A tap
/// anywhere else on a row does not tick it.
Finder tickAreaOf(String text) => find.descendant(
  of: find
      .ancestor(of: find.text(text), matching: find.byType(ChecklistItemTile))
      .first,
  matching: find.byKey(tickAreaKey),
);
