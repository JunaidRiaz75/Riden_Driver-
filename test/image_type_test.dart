import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/utils/image_type.dart';

void main() {
  test('JPEG and PNG are told apart by their bytes; anything else is null', () {
    expect(imageTypeOf(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]))?.mimeType, 'image/jpeg');
    expect(
        imageTypeOf(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]))?.mimeType,
        'image/png');
    expect(imageTypeOf(Uint8List.fromList([0x47, 0x49, 0x46, 0x38])), isNull); // GIF
    expect(imageTypeOf(Uint8List(0)), isNull);
  });
}
