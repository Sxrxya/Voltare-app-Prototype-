import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// file_picker has no saveFile() on the web, so start a browser download.
Future<bool> saveBytes(String fileName, Uint8List bytes) async {
  final blob = web.Blob(
      [bytes.toJS].toJS, web.BlobPropertyBag(type: 'application/octet-stream'));
  final url = web.URL.createObjectURL(blob);
  final link = web.HTMLAnchorElement()
    ..href = url
    ..download = fileName;
  web.document.body!.append(link);
  link.click();
  link.remove();
  Future<void>.delayed(
      const Duration(minutes: 1), () => web.URL.revokeObjectURL(url));
  return true;
}
