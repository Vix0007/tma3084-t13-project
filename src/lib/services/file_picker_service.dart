import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../models/reservation.dart';

/// Thrown when the customer has turned camera access off (FR-03 alternative flow: offer Files instead).
class CameraDeniedException implements Exception {
  const CameraDeniedException();
}

/// UI-04: gets one file from the camera or the phone's files. Returns null when the customer cancels.
abstract class FilePickerService {
  Future<PickedDoc?> pick(DocSource source);
}

class DeviceFilePickerService implements FilePickerService {
  @override
  Future<PickedDoc?> pick(DocSource source) async {
    if (source == DocSource.camera) {
      try {
        // Resized on the phone so a camera photo stays well under 5 MB (BR-09).
        final photo = await ImagePicker()
            .pickImage(source: ImageSource.camera, maxWidth: 1600, maxHeight: 1600, imageQuality: 80);
        if (photo == null) return null;
        return PickedDoc(name: photo.name, bytes: await photo.readAsBytes());
      } on PlatformException catch (e) {
        if (e.code == 'camera_access_denied') throw const CameraDeniedException();
        rethrow;
      }
    }
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['jpg', 'jpeg', 'png', 'pdf'],
      withData: true,
    );
    final file = result?.files.single;
    if (file == null || file.bytes == null) return null;
    return PickedDoc(name: file.name, bytes: file.bytes!);
  }
}

/// Demo mode and tests: returns a small valid JPEG (camera) or PDF (files) without opening anything.
class DemoFilePickerService implements FilePickerService {
  static const jpeg = [0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46];
  static const pdf = [0x25, 0x50, 0x44, 0x46, 0x2D, 0x31, 0x2E, 0x37];

  @override
  Future<PickedDoc?> pick(DocSource source) async => source == DocSource.camera
      ? const PickedDoc(name: 'IC_front.jpg', bytes: jpeg)
      : const PickedDoc(name: 'Rental_form.pdf', bytes: pdf);
}
