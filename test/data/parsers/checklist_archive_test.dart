import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flightsim_aide/data/parsers/checklist_archive.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _zip(Map<String, List<int>> files) {
  final archive = Archive();
  files.forEach(
    (name, bytes) => archive.addFile(ArchiveFile.bytes(name, bytes)),
  );
  return ZipEncoder().encodeBytes(archive);
}

void main() {
  test('a text file is itself', () {
    final file = textFilesIn(
      'clist.txt',
      Uint8List.fromList(utf8.encode('sw_checklist:A')),
    ).single;
    expect(file.fileName, 'clist.txt');
    expect(file.text, 'sw_checklist:A');
  });

  test('a zip gives its text files, sorted, with their paths', () {
    final found = textFilesIn(
      'pack.zip',
      _zip({
        'b/clist.txt': utf8.encode('two'),
        'a/Jet_clist.TXT': utf8.encode('one'),
        'a/readme.pdf': utf8.encode('no'),
        '__MACOSX/a/clist.txt': utf8.encode('no'),
        'big.txt': List.filled(2 * 1024 * 1024 + 1, 65),
      }),
    );
    expect(found.map((f) => f.fileName), ['a/Jet_clist.TXT', 'b/clist.txt']);
    expect(found.map((f) => f.text), ['one', 'two']);
  });

  test('a file over the limit is left out', () {
    expect(textFilesIn('big.txt', Uint8List(2 * 1024 * 1024 + 1)), isEmpty);
  });
}
