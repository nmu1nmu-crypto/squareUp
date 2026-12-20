/// Hands a made file to the person: a download in a browser, the share
/// sheet (Save to Files, email, Drive...) on a phone.
library;

export 'save_file_io.dart' if (dart.library.js_interop) 'save_file_web.dart';
