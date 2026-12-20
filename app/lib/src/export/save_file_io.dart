import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

Future<void> saveFile(
  Uint8List bytes, {
  required String name,
  required String mimeType,
  Rect? origin,
}) async {
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile.fromData(bytes, mimeType: mimeType, name: name)],
      fileNameOverrides: [name],
      subject: name,
      sharePositionOrigin: origin,
    ),
  );
}
