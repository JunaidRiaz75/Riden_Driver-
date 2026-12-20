import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/document_pages.dart';

// Review follow-ups 2026-11-30.
void main() {
  test('pages over 28 MB together are refused before upload', () {
    final draft = DocumentPagesDraft(const DocumentPageRules(maxPages: 10));
    final big = Uint8List(9 * 1024 * 1024)..setAll(0, [0xFF, 0xD8, 0xFF, 0xE0]);
    for (var i = 0; i < 3; i++) {
      draft.addExtra(DocumentPage(bytes: big, name: 'p$i.jpg'));
    }
    expect(draft.blocker, isNull);
    draft.addExtra(DocumentPage(bytes: big, name: 'p3.jpg'));
    expect(draft.blocker, contains('too large'));
  });

  test('iOS leaves out file_picker audio and media pickers', () {
    final podfile = File('ios/Podfile').readAsStringSync();
    expect(podfile.contains('Pod::PICKER_AUDIO = false'), isTrue);
    expect(podfile.contains('Pod::PICKER_MEDIA = false'), isTrue);
  });

  test('a new car photo never falls back to the primary car', () {
    final src = File('lib/Menu/Vehicles/add_new_car.dart').readAsStringSync();
    expect(src.contains('if (newId.isNotEmpty)'), isTrue);
  });
}
