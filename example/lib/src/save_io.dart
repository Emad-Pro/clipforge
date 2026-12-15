import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// Where rendered videos go: Downloads on desktop, app documents on phones.
Future<String> outputPathFor(String name) async {
  Directory? dir;
  if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
    dir = await getDownloadsDirectory();
  }
  dir ??= await getApplicationDocumentsDirectory();
  return '${dir.path}${Platform.pathSeparator}$name';
}

/// Whether videos are written to files (true) or downloaded (false).
const bool rendersToFile = true;

/// Shows the file in the system's file browser, where there is one.
Future<void> reveal(String path) async {
  if (Platform.isWindows) {
    await Process.run('explorer.exe', <String>['/select,', path]);
  } else if (Platform.isMacOS) {
    await Process.run('open', <String>['-R', path]);
  }
}

/// Saves [bytes] as [name]. Unused on platforms that render to files.
Future<void> download(Uint8List bytes, String name) async {}
