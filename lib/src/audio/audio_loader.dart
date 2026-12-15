import 'package:flutter/services.dart';

import '../backend/backend.dart';
import '../errors.dart';
import '../render/files.dart';
import 'audio_clip.dart';
import 'pcm.dart';
import 'wav.dart';

/// Reads and decodes [source] into samples.
///
/// WAV is decoded here; other formats go to [backend].
Future<PcmAudio> loadAudio(
    AudioSource source, FrameforgeBackend backend) async {
  try {
    switch (source) {
      case AssetAudioSource(:final String key, :final AssetBundle? bundle):
        final ByteData data = await (bundle ?? rootBundle).load(key);
        return await _decodeBytes(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          _extensionOf(key),
          backend,
        );
      case FileAudioSource(:final String path):
        final Uint8List head = await readHead(path, 12);
        if (looksLikeWav(head)) return decodeWav(await readBytes(path));
        return await backend.decodeAudio(AudioInput(path: path));
      case BytesAudioSource(:final Uint8List bytes, :final String? extension):
        return await _decodeBytes(bytes, extension, backend);
    }
  } on AudioDecodeException catch (e) {
    throw AudioDecodeException(e.message, source: source.describe);
  } on FormatException catch (e) {
    throw AudioDecodeException(e.message, source: source.describe);
  } on FrameforgeException {
    rethrow;
  } catch (e) {
    throw AudioDecodeException('$e', source: source.describe);
  }
}

Future<PcmAudio> _decodeBytes(
  Uint8List bytes,
  String? extension,
  FrameforgeBackend backend,
) async {
  if (looksLikeWav(bytes)) return decodeWav(bytes);
  return backend.decodeAudio(AudioInput(bytes: bytes, extension: extension));
}

String? _extensionOf(String name) {
  final int dot = name.lastIndexOf('.');
  if (dot < 0 || dot == name.length - 1) return null;
  return name.substring(dot + 1).toLowerCase();
}
