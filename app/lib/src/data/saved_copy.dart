import 'saved_copy_none.dart' if (dart.library.io) 'saved_copy_file.dart';

/// Where the copy of my groups lives between runs of the app, so it can open
/// with them showing, even without signal. It holds one piece of text.
abstract class SavedCopy {
  /// On a phone: a file only this app can read, left out of backups. Null in
  /// a browser, which may be a shared computer.
  static SavedCopy? forDevice() => createSavedCopy();

  Future<String?> read();
  Future<void> write(String text);
  Future<void> delete();
}
