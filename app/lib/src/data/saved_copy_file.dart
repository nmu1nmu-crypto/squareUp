import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'saved_copy.dart';

SavedCopy createSavedCopy() => FileSavedCopy();

class FileSavedCopy implements SavedCopy {
  FileSavedCopy([this._folder]);

  /// For tests. The app uses its cache folder, which phones don't back up.
  final Directory? _folder;

  Future<File> _file() async {
    final folder = _folder ?? await getApplicationCacheDirectory();
    return File('${folder.path}/groups.json');
  }

  @override
  Future<String?> read() async {
    final file = await _file();
    return await file.exists() ? await file.readAsString() : null;
  }

  @override
  Future<void> write(String text) async {
    final file = await _file();
    // Written aside then swapped in, so a crash can't leave half a file.
    final next = File('${file.path}.new');
    await next.writeAsString(text, flush: true);
    await next.rename(file.path);
  }

  @override
  Future<void> delete() async {
    final file = await _file();
    for (final f in [file, File('${file.path}.new')]) {
      if (await f.exists()) await f.delete();
    }
  }
}
