import 'dart:io';
import 'dart:typed_data';

/// Whether this platform has a file system that frameforge can write to.
const bool kHasFileSystem = true;

/// A new path in the temporary folder, ending in [extension].
String tempPath(String extension) =>
    '${Directory.systemTemp.path}${Platform.pathSeparator}'
    'frameforge_${DateTime.now().microsecondsSinceEpoch}.$extension';

/// The whole content of the file at [path].
Future<Uint8List> readBytes(String path) => File(path).readAsBytes();

/// The first [count] bytes of the file at [path], or fewer if it is shorter.
Future<Uint8List> readHead(String path, int count) async {
  final RandomAccessFile file = await File(path).open();
  try {
    return await file.read(count);
  } finally {
    await file.close();
  }
}

/// Writes [bytes] to the file at [path], replacing it.
Future<void> writeBytes(String path, Uint8List bytes) =>
    File(path).writeAsBytes(bytes, flush: true);

/// Size of the file at [path] in bytes.
Future<int> fileSize(String path) => File(path).length();

/// Deletes the file at [path] when it exists.
Future<void> deleteFile(String path) async {
  try {
    await File(path).delete();
  } on FileSystemException {
    // Already gone, or locked by another program: nothing to clean up.
  }
}

/// Creates the folder that will hold [path], when it is missing.
Future<void> ensureParent(String path) async {
  await File(path).parent.create(recursive: true);
}
