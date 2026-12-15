import 'package:flutter/foundation.dart';

/// Where a render writes its MP4.
@immutable
sealed class RenderOutput {
  const RenderOutput();

  /// Writes the video to the file at [path], replacing it if it exists.
  ///
  /// Not available on the web; use [RenderOutput.memory] there.
  const factory RenderOutput.file(String path) = FileRenderOutput;

  /// Keeps the video in memory and returns it in [RenderResult.bytes].
  ///
  /// The whole video is held in memory, so prefer [RenderOutput.file] for
  /// long videos on devices.
  const factory RenderOutput.memory() = MemoryRenderOutput;
}

/// A [RenderOutput] that writes a file.
class FileRenderOutput extends RenderOutput {
  /// Writes to [path].
  const FileRenderOutput(this.path);

  /// Absolute path of the MP4 file to write.
  final String path;
}

/// A [RenderOutput] that keeps the video in memory.
class MemoryRenderOutput extends RenderOutput {
  /// Keeps the video in memory.
  const MemoryRenderOutput();
}

/// How sharp the video is, as bits spent on each pixel of each frame.
///
/// For 1080×1920 at 30 fps: [low] is about 3 Mbit/s, [medium] about
/// 5 Mbit/s, [high] about 7.5 Mbit/s and [max] about 12.4 Mbit/s.
enum VideoQuality {
  /// Small files for previews and messages.
  low(0.05),

  /// Good for social media, which encodes the video again anyway.
  medium(0.08),

  /// Crisp text and gradients. The default.
  high(0.12),

  /// For archiving or further editing.
  max(0.2);

  const VideoQuality(this.bitsPerPixel);

  /// Bits per pixel per frame.
  final double bitsPerPixel;

  /// Bitrate in bits per second for frames of [width] × [height] at [fps].
  int bitrateFor(int width, int height, int fps) =>
      (width * height * fps * bitsPerPixel).round();
}

/// Settings of one render.
@immutable
class RenderSettings {
  /// Creates the settings. The defaults suit most videos.
  const RenderSettings({
    this.scale = 1.0,
    this.quality = VideoQuality.high,
    this.videoBitrate,
    this.audioBitrate = 128000,
    this.keyframeInterval = const Duration(seconds: 2),
    this.hardwareAcceleration = true,
    this.holdTimeout = const Duration(seconds: 30),
    this.framesInFlight = 3,
  })  : assert(scale > 0, 'scale must be positive'),
        assert(framesInFlight > 0, 'framesInFlight must be positive');

  /// Physical pixels per logical pixel of the composition.
  ///
  /// A composition of 540×960 rendered at scale 2 gives a 1080×1920 video
  /// with every detail drawn at full resolution.
  final double scale;

  /// Picks the bitrate when [videoBitrate] is null.
  final VideoQuality quality;

  /// H.264 bitrate in bits per second. Overrides [quality].
  final int? videoBitrate;

  /// AAC bitrate in bits per second.
  final int audioBitrate;

  /// Time between two key frames. Shorter seeks faster and costs size.
  final Duration keyframeInterval;

  /// Whether the encoder may use the GPU. It falls back to software when
  /// the GPU cannot take the video.
  final bool hardwareAcceleration;

  /// How long a frame may wait for its `RenderHold`s and images.
  final Duration holdTimeout;

  /// Frames handed to the encoder before the renderer waits for it.
  ///
  /// More frames keep both busy, at the cost of memory: each 1080p frame
  /// is about 8 MB.
  final int framesInFlight;
}

/// What a render is doing.
enum RenderPhase {
  /// Decoding and mixing the sound, and starting the encoder.
  preparing,

  /// Drawing and encoding frames.
  rendering,

  /// Writing the end of the file.
  finishing,

  /// The video is ready.
  done,
}

/// How far a render has come.
@immutable
class RenderProgress {
  /// Describes the state of a render.
  const RenderProgress({
    required this.phase,
    required this.framesDone,
    required this.frameCount,
    required this.elapsed,
  });

  /// What the render is doing.
  final RenderPhase phase;

  /// Frames drawn and handed to the encoder.
  final int framesDone;

  /// Frames in the video.
  final int frameCount;

  /// Time since the render started.
  final Duration elapsed;

  /// Share of the work done, from 0.0 to 1.0.
  double get fraction => switch (phase) {
        RenderPhase.preparing => 0,
        RenderPhase.rendering => framesDone / frameCount * 0.98,
        RenderPhase.finishing => 0.99,
        RenderPhase.done => 1,
      };

  /// Frames rendered per second so far.
  double get framesPerSecond => elapsed.inMicroseconds == 0
      ? 0
      : framesDone * 1000000 / elapsed.inMicroseconds;

  /// Estimated time until the frames are done, once a few are.
  Duration? get remaining {
    if (phase != RenderPhase.rendering || framesDone < 5) return null;
    final double perFrame = elapsed.inMicroseconds / framesDone;
    return Duration(
      microseconds: (perFrame * (frameCount - framesDone)).round(),
    );
  }

  @override
  String toString() =>
      'RenderProgress(${phase.name}, $framesDone/$frameCount, $elapsed)';
}

/// A finished video.
@immutable
class RenderResult {
  /// Describes a finished render.
  const RenderResult({
    required this.width,
    required this.height,
    required this.fps,
    required this.frameCount,
    required this.elapsed,
    required this.hasAudio,
    this.path,
    this.bytes,
    this.size,
    this.encoderName,
    this.warnings = const <String>[],
  });

  /// The MP4 file, for [RenderOutput.file].
  final String? path;

  /// The MP4 content, for [RenderOutput.memory].
  final Uint8List? bytes;

  /// Size of the MP4 in bytes, when it is known.
  final int? size;

  /// Width of the video in pixels.
  final int width;

  /// Height of the video in pixels.
  final int height;

  /// Frames per second.
  final int fps;

  /// Frames in the video.
  final int frameCount;

  /// Length of the video.
  Duration get duration =>
      Duration(microseconds: (frameCount * 1000000 / fps).round());

  /// Time the render took.
  final Duration elapsed;

  /// Whether the video has a sound track.
  final bool hasAudio;

  /// The encoder that did the work, when the platform tells.
  final String? encoderName;

  /// Things that worked differently than asked.
  final List<String> warnings;

  @override
  String toString() => 'RenderResult(${width}x$height, $frameCount frames, '
      '${size ?? bytes?.length ?? '?'} bytes, $elapsed)';
}
