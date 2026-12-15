/// The encoder layer under frameforge's renderer.
///
/// Most apps never need this library. Use it to replace the encoder, for
/// example with a fake in tests, or to bring frameforge to a platform it
/// does not support yet:
///
/// ```dart
/// FrameforgeBackend.instance = MyLinuxBackend();
/// ```
library;

export 'src/audio/pcm.dart' show PcmAudio;
export 'src/audio/wav.dart' show decodeWav, encodeWav;
export 'src/backend/backend.dart';
export 'src/errors.dart';
export 'src/mp4/mp4_muxer.dart' show Mp4AudioCodec, Mp4Muxer;
