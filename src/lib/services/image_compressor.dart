import 'dart:typed_data';

import 'package:flutter_image_compress/flutter_image_compress.dart';

import '../core/booking_rules.dart';

/// CI-07, NFR-SUS-01: a JPEG or PNG over 1 MB is resized to 1600 px and saved as JPEG (quality 80) before upload.
/// Runs after BookingRules.validateFile, so the 5 MB limit is checked on the original file (FR-03 AC2).
abstract class ImageCompressor {
  Future<List<int>> shrink(List<int> bytes);
}

class DeviceImageCompressor implements ImageCompressor {
  static const limitBytes = 1024 * 1024;

  @override
  Future<List<int>> shrink(List<int> bytes) async {
    final mime = BookingRules.mimeOf(bytes);
    if (bytes.length <= limitBytes || mime == null || mime == 'application/pdf') return bytes;
    try {
      final out = await FlutterImageCompress.compressWithList(
        Uint8List.fromList(bytes),
        minWidth: 1600,
        minHeight: 1600,
        quality: 80,
      );
      return out.isNotEmpty && out.length < bytes.length ? out : bytes;
    } catch (_) {
      return bytes; // the original already passed the 5 MB check, so it can still be uploaded
    }
  }
}

/// Demo mode and tests: files are uploaded as they are.
class NoImageCompressor implements ImageCompressor {
  @override
  Future<List<int>> shrink(List<int> bytes) async => bytes;
}
