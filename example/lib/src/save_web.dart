import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// The web renders into memory; the name is only used for the download.
Future<String> outputPathFor(String name) async => name;

/// Whether videos are written to files (true) or downloaded (false).
const bool rendersToFile = false;

/// The browser has no file browser to open.
Future<void> reveal(String path) async {}

/// Saves [bytes] through the browser's download.
Future<void> download(Uint8List bytes, String name) async {
  final web.Blob blob = web.Blob(
    <JSAny>[bytes.toJS].toJS,
    web.BlobPropertyBag(type: 'video/mp4'),
  );
  final String url = web.URL.createObjectURL(blob);
  final web.HTMLAnchorElement anchor = web.HTMLAnchorElement()
    ..href = url
    ..download = name;
  web.document.body!.append(anchor);
  anchor.click();
  anchor.remove();
  web.URL.revokeObjectURL(url);
}
