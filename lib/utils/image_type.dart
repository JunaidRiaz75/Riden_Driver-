import 'dart:typed_data';

import 'package:http_parser/http_parser.dart';

/// JPEG or PNG, told apart by the bytes themselves. The API checks the
/// declared Content-Type against the file's magic bytes and refuses
/// anything else (and `MultipartFile.fromPath` without a contentType sends
/// application/octet-stream, which it refuses as "Unsupported file type").
/// Null for any other format.
MediaType? imageTypeOf(Uint8List bytes) {
  if (bytes.length >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
    return MediaType('image', 'jpeg');
  }
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47) {
    return MediaType('image', 'png');
  }
  return null;
}
