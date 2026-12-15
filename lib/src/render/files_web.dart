import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

/// Whether this platform has a file system that frameforge can write to.
const bool kHasFileSystem = false;

Never _noFiles() => throw UnsupportedError(
      'The web has no file system. Render to RenderOutput.memory() and save '
      'the bytes with a download.',
    );

/// A new path in the temporary folder, ending in [extension].
String tempPath(String extension) => _noFiles();

/// The whole content of the file at [path].
Future<Uint8List> readBytes(String path) async => _noFiles();

/// The first [count] bytes of the file at [path].
Future<Uint8List> readHead(String path, int count) async => _noFiles();

/// Writes [bytes] to the file at [path].
Future<void> writeBytes(String path, Uint8List bytes) async => _noFiles();

/// Size of the file at [path] in bytes.
Future<int> fileSize(String path) async => _noFiles();

/// Deletes the file at [path].
Future<void> deleteFile(String path) async {}

/// Creates the folder that will hold [path].
Future<void> ensureParent(String path) async => _noFiles();

@JS('fetch')
external JSPromise<JSObject> _fetch(JSString url);

/// Downloads [url] with the browser's `fetch` and returns the body. The
/// server must allow the page's origin (CORS).
Future<Uint8List> fetchBytes(Uri url) async {
  final JSObject response = await _fetch(url.toString().toJS).toDart;
  if (!response.getProperty<JSBoolean>('ok'.toJS).toDart) {
    final int status = response.getProperty<JSNumber>('status'.toJS).toDartInt;
    throw StateError('HTTP $status');
  }
  final JSArrayBuffer body = await response
      .callMethod<JSPromise<JSArrayBuffer>>('arrayBuffer'.toJS)
      .toDart;
  return body.toDart.asUint8List();
}
