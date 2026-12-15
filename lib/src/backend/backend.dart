import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../audio/pcm.dart';
import 'default_backend.dart';

/// Settings for one video encoder.
@immutable
class EncoderConfig {
  /// Describes the video to encode.
  const EncoderConfig({
    required this.width,
    required this.height,
    required this.fps,
    required this.videoBitrate,
    required this.keyframeInterval,
    this.audio,
    this.outputPath,
    this.hardwareAcceleration = true,
  });

  /// Width of each frame in pixels, an even number.
  final int width;

  /// Height of each frame in pixels, an even number.
  final int height;

  /// Frames per second.
  final int fps;

  /// Target H.264 bitrate in bits per second.
  final int videoBitrate;

  /// Frames between two key frames.
  final int keyframeInterval;

  /// The sound track, or null for a silent video.
  final AudioEncoderConfig? audio;

  /// Where to write the MP4 file. Null keeps the file in memory, which is
  /// what the web does.
  final String? outputPath;

  /// Whether the encoder may use the GPU. The encoder falls back to
  /// software when the GPU cannot take the video.
  final bool hardwareAcceleration;

  /// The settings as sent to a platform channel.
  Map<String, Object?> toMap() => <String, Object?>{
        'width': width,
        'height': height,
        'fps': fps,
        'videoBitrate': videoBitrate,
        'keyframeInterval': keyframeInterval,
        'outputPath': outputPath,
        'hardwareAcceleration': hardwareAcceleration,
        'audio': audio?.toMap(),
      };
}

/// Settings for the AAC sound track.
@immutable
class AudioEncoderConfig {
  /// Describes the sound track.
  const AudioEncoderConfig({
    required this.sampleRate,
    required this.channels,
    required this.bitrate,
  });

  /// Sample frames per second.
  final int sampleRate;

  /// Number of channels.
  final int channels;

  /// Target bitrate in bits per second.
  final int bitrate;

  /// The settings as sent to a platform channel.
  Map<String, Object?> toMap() => <String, Object?>{
        'sampleRate': sampleRate,
        'channels': channels,
        'bitrate': bitrate,
      };
}

/// What an encoder produced.
@immutable
class EncodedVideo {
  /// Describes a finished video.
  const EncodedVideo({
    this.path,
    this.bytes,
    this.encoderName,
    this.warnings = const <String>[],
  });

  /// The MP4 file, when the encoder wrote one.
  final String? path;

  /// The MP4 content, when the encoder kept it in memory.
  final Uint8List? bytes;

  /// The name of the encoder that did the work, when the platform tells.
  final String? encoderName;

  /// Things that worked differently than asked, such as a sound track in
  /// Opus because the browser has no AAC encoder.
  final List<String> warnings;
}

/// A sound file to decode, given by path or by content.
@immutable
class AudioInput {
  /// Exactly one of [path] and [bytes] is set.
  const AudioInput({this.path, this.bytes, this.extension})
      : assert((path == null) != (bytes == null), 'give a path or bytes');

  /// The file on the device.
  final String? path;

  /// The content of the file.
  final Uint8List? bytes;

  /// The file type, such as `mp3`, when it is known.
  final String? extension;
}

/// One video being encoded.
abstract class EncoderSession {
  /// Encodes one frame of RGBA pixels, `width * height * 4` bytes, with
  /// premultiplied alpha. Frames arrive in order, starting at 0.
  Future<void> addFrame(Uint8List rgba, int index);

  /// Encodes signed 16-bit interleaved samples, following the ones already
  /// sent.
  Future<void> addAudio(Int16List samples);

  /// Writes the end of the file and releases the encoder.
  Future<EncodedVideo> finish();

  /// Stops encoding, deletes the partial file and releases the encoder.
  Future<void> cancel();
}

/// Encodes video and decodes sound for one platform.
///
/// frameforge picks the right backend by itself. Replace [instance] to use
/// your own, for example a fake in tests or an encoder for a platform that
/// frameforge does not support.
abstract class FrameforgeBackend {
  /// The backend used by the renderer.
  static FrameforgeBackend get instance => _instance ??= createDefaultBackend();
  static set instance(FrameforgeBackend value) => _instance = value;
  static FrameforgeBackend? _instance;

  /// Whether this device can encode video, and why not.
  ///
  /// Returns null when it can, or the reason when it cannot.
  Future<String?> unsupportedReason();

  /// Starts encoding a video.
  Future<EncoderSession> start(EncoderConfig config);

  /// Decodes a compressed sound file into samples.
  Future<PcmAudio> decodeAudio(AudioInput input);
}
