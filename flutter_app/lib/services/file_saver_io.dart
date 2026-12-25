import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

/// Opens the system save dialog. Returns false when the user cancels.
Future<bool> saveBytes(String fileName, Uint8List bytes) async =>
    await FilePicker.platform.saveFile(fileName: fileName, bytes: bytes) != null;
