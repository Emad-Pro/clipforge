import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../audio/audio_clip.dart';
import '../audio/audio_loader.dart';
import '../audio/mixer.dart';
import '../audio/pcm.dart';
import '../backend/backend.dart';
import '../core/composition.dart';
import '../core/render_hold.dart';
import '../errors.dart';
import '../fonts/video_font.dart';
import 'files.dart';
import 'offscreen_stage.dart';
import 'render_types.dart';

/// Renders [VideoComposition]s to MP4.
///
/// ```dart
/// final result = await VideoRenderer.render(
///   composition,
///   output: RenderOutput.file('${dir.path}/intro.mp4'),
///   onProgress: (p) => setState(() => progress = p.fraction),
/// );
/// ```
///
/// Use [start] instead when the render must be cancellable.
abstract final class VideoRenderer {
  /// Whether this device can render video.
  ///
  /// Returns null when it can, or the reason when it cannot, such as a
  /// browser without WebCodecs.
  static Future<String?> unsupportedReason() =>
      FrameforgeBackend.instance.unsupportedReason();

  /// Renders [composition] and returns the finished video.
  static Future<RenderResult> render(
    VideoComposition composition, {
    required RenderOutput output,
    RenderSettings settings = const RenderSettings(),
    ValueChanged<RenderProgress>? onProgress,
  }) {
    final RenderJob job =
        start(composition, output: output, settings: settings);
    if (onProgress != null) job.addListener(() => onProgress(job.progress));
    return job.result;
  }

  /// Starts rendering [composition] and returns a job that reports its
  /// progress and can be cancelled.
  ///
  /// The job is a [ChangeNotifier] whose [RenderJob.progress] changes as
  /// frames are done, so it plugs into [ListenableBuilder].
  static RenderJob start(
    VideoComposition composition, {
    required RenderOutput output,
    RenderSettings settings = const RenderSettings(),
  }) {
    final RenderJob job = RenderJob._(composition, output, settings);
    job._run();
    return job;
  }
}

/// A render in progress.
class RenderJob extends ChangeNotifier {
  RenderJob._(this.composition, this.output, this.settings)
      : _progress = RenderProgress(
          phase: RenderPhase.preparing,
          framesDone: 0,
          frameCount: composition.frameCount,
          elapsed: Duration.zero,
        );

  /// The composition being rendered.
  final VideoComposition composition;

  /// Where the video goes.
  final RenderOutput output;

  /// The settings of this render.
  final RenderSettings settings;

  final Completer<RenderResult> _completer = Completer<RenderResult>();
  final Stopwatch _clock = Stopwatch();
  RenderProgress _progress;
  bool _cancelled = false;

  /// How far the render has come. Listeners hear every change.
  RenderProgress get progress => _progress;

  /// The finished video. Completes with a [FrameforgeException] when the
  /// render fails, and with [RenderCancelledException] after [cancel].
  Future<RenderResult> get result => _completer.future;

  /// Whether [cancel] was called.
  bool get isCancelled => _cancelled;

  /// Stops the render as soon as possible and deletes the partial file.
  void cancel() => _cancelled = true;

  void _report(RenderPhase phase, int framesDone) {
    _progress = RenderProgress(
      phase: phase,
      framesDone: framesDone,
      frameCount: composition.frameCount,
      elapsed: _clock.elapsed,
    );
    notifyListeners();
  }

  void _checkCancelled() {
    if (_cancelled) throw const RenderCancelledException();
  }

  Future<void> _run() async {
    _clock.start();
    try {
      final RenderResult result = await _render();
      _completer.complete(result);
    } catch (error, stack) {
      _completer.completeError(error, stack);
    } finally {
      _clock.stop();
    }
  }

  Future<RenderResult> _render() async {
    final VideoComposition c = composition;
    final FrameforgeBackend backend = FrameforgeBackend.instance;
    final int width = (c.size.width * settings.scale).round();
    final int height = (c.size.height * settings.scale).round();
    _validate(width, height);

    final String? reason = await backend.unsupportedReason();
    if (reason != null) throw UnsupportedPlatformException(reason);
    _checkCancelled();

    // Sound first: a missing file should fail before any frame is drawn.
    final int frameCount = c.frameCount;
    final int audioFrames = (frameCount * kAudioSampleRate / c.fps).round();
    AudioMixer? mixer;
    if (c.audio.isNotEmpty) {
      final Map<AudioSource, PcmAudio> decoded = <AudioSource, PcmAudio>{};
      final List<MixerTrack> tracks = <MixerTrack>[];
      for (final AudioClip clip in c.audio) {
        final PcmAudio pcm =
            decoded[clip.source] ??= await loadAudio(clip.source, backend);
        tracks.add(MixerTrack(clip, pcm));
        _checkCancelled();
      }
      mixer = AudioMixer(tracks, frames: audioFrames);
    }
    if (c.fonts.isNotEmpty) {
      await VideoFont.loadAll(c.fonts);
      _checkCancelled();
    }

    final bool toFile = output is FileRenderOutput;
    final bool native = kHasFileSystem;
    String? path;
    if (native) {
      path = toFile ? (output as FileRenderOutput).path : tempPath('mp4');
      await ensureParent(path);
    } else if (toFile) {
      throw const InvalidCompositionException(
        'RenderOutput.file is not available on the web. Use '
        'RenderOutput.memory() and download the bytes.',
      );
    }

    final EncoderSession session = await backend.start(
      EncoderConfig(
        width: width,
        height: height,
        fps: c.fps,
        videoBitrate: settings.videoBitrate ??
            settings.quality.bitrateFor(width, height, c.fps),
        keyframeInterval: math.max(
          1,
          (settings.keyframeInterval.inMicroseconds * c.fps / 1000000).round(),
        ),
        outputPath: path,
        hardwareAcceleration: settings.hardwareAcceleration,
        audio: mixer == null
            ? null
            : AudioEncoderConfig(
                sampleRate: kAudioSampleRate,
                channels: kAudioChannels,
                bitrate: settings.audioBitrate,
              ),
      ),
    );

    final ui.FlutterView view =
        WidgetsBinding.instance.platformDispatcher.implicitView ??
            WidgetsBinding.instance.platformDispatcher.views.first;
    final OffscreenStage stage = OffscreenStage(view: view, size: c.size);
    final ValueNotifier<int> frame = ValueNotifier<int>(0);
    final RenderHoldRegistry holds = RenderHoldRegistry();
    bool finished = false;
    try {
      stage.mount(CompositionView(composition: c, frame: frame, holds: holds));
      _report(RenderPhase.rendering, 0);

      final Queue<Future<void>> inFlight = Queue<Future<void>>();
      int audioSent = 0;
      // Audio runs half a second ahead of the video, in pieces of a tenth of
      // a second, so muxers that interleave never wait for sound.
      const int audioLead = kAudioSampleRate ~/ 2;
      const int audioChunk = kAudioSampleRate ~/ 10;

      for (int i = 0; i < frameCount; i++) {
        _checkCancelled();
        frame.value = i;
        await _settle(stage, holds, i);
        stage.flush();
        final ui.Image image = await stage.capture(settings.scale);
        final ByteData? data;
        try {
          if (image.width != width || image.height != height) {
            throw EncoderException(
              'Frame $i is ${image.width}x${image.height}, expected '
              '${width}x$height.',
              code: 'frame_size',
            );
          }
          data = await image.toByteData();
        } finally {
          image.dispose();
        }
        final Uint8List rgba =
            data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);

        if (mixer != null) {
          final int target = math.min(
            audioFrames,
            ((i + 1) * kAudioSampleRate / c.fps).round() + audioLead,
          );
          while (audioSent < target) {
            final int count = math.min(audioChunk, target - audioSent);
            inFlight.add(
                session.addAudio(mixer.render(audioSent, count))..ignore());
            audioSent += count;
          }
        }

        // ignore() keeps a failure from surfacing as unhandled before it is
        // awaited below; awaiting it still throws.
        inFlight.add(session.addFrame(rgba, i)..ignore());
        while (inFlight.length > settings.framesInFlight) {
          await inFlight.removeFirst();
        }
        _report(RenderPhase.rendering, i + 1);
      }
      while (inFlight.isNotEmpty) {
        await inFlight.removeFirst();
      }
      if (mixer != null) {
        while (audioSent < audioFrames) {
          final int count = math.min(audioChunk, audioFrames - audioSent);
          await session.addAudio(mixer.render(audioSent, count));
          audioSent += count;
        }
      }
      _checkCancelled();

      _report(RenderPhase.finishing, frameCount);
      final EncodedVideo encoded = await session.finish();
      finished = true;

      // Native encoders write the file; the web and custom backends may
      // return the bytes instead.
      Uint8List? bytes = encoded.bytes;
      int? size;
      if (toFile) {
        if (bytes != null) await writeBytes(path!, bytes);
        bytes = null;
        size = await fileSize(path!);
      } else {
        if (bytes == null) {
          final String written = encoded.path ?? path!;
          bytes = await readBytes(written);
          await deleteFile(written);
        } else if (path != null) {
          await deleteFile(path);
        }
        size = bytes.length;
      }
      _report(RenderPhase.done, frameCount);
      return RenderResult(
        path: toFile ? path : null,
        bytes: toFile ? null : bytes,
        size: size,
        width: width,
        height: height,
        fps: c.fps,
        frameCount: frameCount,
        elapsed: _clock.elapsed,
        hasAudio: mixer != null,
        encoderName: encoded.encoderName,
        warnings: encoded.warnings,
      );
    } finally {
      if (!finished) {
        try {
          await session.cancel();
        } catch (_) {
          // The original error matters more than a failed clean-up.
        }
        if (path != null && !toFile) await deleteFile(path);
      }
      stage.dispose();
      frame.dispose();
      holds.dispose();
    }
  }

  void _validate(int width, int height) {
    final VideoComposition c = composition;
    if (c.size.width <= 0 || c.size.height <= 0) {
      throw InvalidCompositionException(
        'The composition size ${c.size} is empty.',
      );
    }
    if (width.isOdd || height.isOdd) {
      throw InvalidCompositionException(
        'The video would be ${width}x$height pixels. H.264 needs even sides: '
        'change the composition size or the render scale.',
      );
    }
    if (width < 16 || height < 16) {
      throw InvalidCompositionException(
        'The video would be ${width}x$height pixels; the smallest is 16x16.',
      );
    }
    if (width > 4096 || height > 4096) {
      throw InvalidCompositionException(
        'The video would be ${width}x$height pixels. Encoders on phones and '
        'browsers stop at 4096 pixels per side.',
      );
    }
  }

  /// Waits until the frame has no pending holds or images, rebuilding as
  /// they complete.
  Future<void> _settle(
    OffscreenStage stage,
    RenderHoldRegistry holds,
    int index,
  ) async {
    stage.build();
    final ImageCache cache = PaintingBinding.instance.imageCache;
    if (!holds.hasPending && cache.pendingImageCount == 0) return;
    final Stopwatch waited = Stopwatch()..start();
    int delayMs = 1;
    while (holds.hasPending || cache.pendingImageCount > 0) {
      _checkCancelled();
      if (waited.elapsed > settings.holdTimeout) {
        final List<String> labels = <String>[
          ...holds.pendingLabels,
          if (cache.pendingImageCount > 0)
            '${cache.pendingImageCount} image(s) still loading',
        ];
        throw RenderHoldTimeoutException(
          'Frame $index waited ${settings.holdTimeout.inSeconds} s for: '
          '${labels.join(', ')}.',
          frame: index,
          labels: labels,
        );
      }
      await Future<void>.delayed(Duration(milliseconds: delayMs));
      delayMs = math.min(delayMs * 2, 32);
      stage.build();
    }
  }
}
