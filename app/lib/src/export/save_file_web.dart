import 'dart:js_interop';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

Future<void> saveFile(
  Uint8List bytes, {
  required String name,
  required String mimeType,
  Rect? origin,
}) async {
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mimeType));
  final url = web.URL.createObjectURL(blob);
  final link = web.HTMLAnchorElement()
    ..href = url
    ..download = name
    ..style.display = 'none';
  web.document.body!.append(link);
  link.click();
  link.remove();
  // Give the browser a moment to start the download before freeing it.
  await Future<void>.delayed(const Duration(seconds: 1));
  web.URL.revokeObjectURL(url);
}
