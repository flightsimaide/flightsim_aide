import 'package:flightsim_aide/data/repositories/library/checklist_library_repository_example.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every example entry has a category and a manufacturer', () async {
    final result = await const ExampleChecklistLibraryRepository().entries();
    final entries = result.valueOrNull!;
    expect(entries, isNotEmpty);
    for (final entry in entries) {
      expect(entry.categories, isNotEmpty);
      expect(entry.manufacturer, isNotEmpty);
    }
  });
}
