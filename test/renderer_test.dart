import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frameforge/frameforge.dart';
import 'package:frameforge/frameforge_backend.dart';

import 'support/fake_backend.dart';

/// A composition whose red channel is ten times the frame number.
VideoComposition _counter({
  int fps = 10,
  Duration duration = const Duration(seconds: 1),
  List<AudioClip> audio = const <AudioClip>[],
  Size size = const Size(32, 16),
}) =>
    VideoComposition(
      size: size,
      fps: fps,
      duration: duration,
      audio: audio,
      builder: (BuildContext context, VideoFrame f) =>
          ColoredBox(color: Color.fromARGB(255, f.frame * 10, 0, 100)),
    );

Future<T> _run<T>(WidgetTester tester, Future<T> Function() body) async =>
    (await tester.runAsync(body)) as T;

void main() {
  late FakeBackend backend;

  setUp(() {
    backend = FakeBackend();
    FrameforgeBackend.instance = backend;
  });

  testWidgets('renders every frame in order with the right pixels', (
    WidgetTester tester,
  ) async {
    final List<RenderProgress> progress = <RenderProgress>[];
    final RenderResult result = await _run(
      tester,
      () => VideoRenderer.render(
        _counter(),
        output: const RenderOutput.memory(),
        onProgress: progress.add,
      ),
    );
    expect(backend.indexes, List<int>.generate(10, (int i) => i));
    for (int i = 0; i < 10; i++) {
      final Uint8List f = backend.frames[i];
      expect(f.length, 32 * 16 * 4);
      expect(f.sublist(0, 4), <int>[i * 10, 0, 100, 255]);
    }
    expect(backend.finished, isTrue);
    expect(backend.config!.width, 32);
    expect(backend.config!.height, 16);
    expect(backend.config!.fps, 10);
    expect(backend.config!.audio, isNull);
    expect(backend.config!.keyframeInterval, 20);
    expect(result.bytes, hasLength(4));
    expect(result.path, isNull);
    expect(result.frameCount, 10);
    expect(result.duration, const Duration(seconds: 1));
    expect(result.encoderName, 'fake');
    expect(progress.first.phase, RenderPhase.rendering);
    expect(progress.last.phase, RenderPhase.done);
    expect(progress.last.fraction, 1);
    expect(
      progress.where((RenderProgress p) => p.phase == RenderPhase.rendering),
      hasLength(11),
    );
  });

  testWidgets('scale multiplies the pixel size', (WidgetTester tester) async {
    await _run(
      tester,
      () => VideoRenderer.render(
        _counter(duration: const Duration(milliseconds: 100)),
        output: const RenderOutput.memory(),
        settings: const RenderSettings(scale: 2),
      ),
    );
    expect(backend.config!.width, 64);
    expect(backend.frames.single.length, 64 * 32 * 4);
  });

  testWidgets('quality and bitrate settings reach the encoder', (
    WidgetTester tester,
  ) async {
    await _run(
      tester,
      () => VideoRenderer.render(
        _counter(duration: const Duration(milliseconds: 100)),
        output: const RenderOutput.memory(),
        settings: const RenderSettings(quality: VideoQuality.low),
      ),
    );
    expect(backend.config!.videoBitrate, (32 * 16 * 10 * 0.05).round());
    await _run(
      tester,
      () => VideoRenderer.render(
        _counter(duration: const Duration(milliseconds: 100)),
        output: const RenderOutput.memory(),
        settings: const RenderSettings(videoBitrate: 123456),
      ),
    );
    expect(backend.config!.videoBitrate, 123456);
  });

  testWidgets('rejects odd and oversized videos before encoding', (
    WidgetTester tester,
  ) async {
    Future<Object?> failure(VideoComposition c) =>
        _run<Object?>(tester, () async {
          try {
            await VideoRenderer.render(c, output: const RenderOutput.memory());
          } catch (e) {
            return e;
          }
          return null;
        });
    expect(
      await failure(_counter(size: const Size(33, 16))),
      isA<InvalidCompositionException>(),
    );
    expect(
      await failure(_counter(size: const Size(5000, 16))),
      isA<InvalidCompositionException>(),
    );
    expect(backend.config, isNull);
  });

  testWidgets('reports an unsupported platform', (WidgetTester tester) async {
    FrameforgeBackend.instance = FakeBackend(unsupported: 'no encoder here');
    final Object? error = await _run<Object?>(tester, () async {
      try {
        await VideoRenderer.render(_counter(),
            output: const RenderOutput.memory());
      } catch (e) {
        return e;
      }
      return null;
    });
    expect(error, isA<UnsupportedPlatformException>());
    expect((error! as FrameforgeException).message, 'no encoder here');
  });

  testWidgets('an encoder failure cancels the session', (
    WidgetTester tester,
  ) async {
    backend = FakeBackend(failAtFrame: 3);
    FrameforgeBackend.instance = backend;
    final Object? error = await _run<Object?>(tester, () async {
      try {
        await VideoRenderer.render(_counter(),
            output: const RenderOutput.memory());
      } catch (e) {
        return e;
      }
      return null;
    });
    expect(error, isA<EncoderException>());
    expect(backend.cancelled, isTrue);
    expect(backend.finished, isFalse);
  });

  testWidgets('cancel stops the render', (WidgetTester tester) async {
    final Object? error = await _run<Object?>(tester, () async {
      final RenderJob job = VideoRenderer.start(
        _counter(duration: const Duration(seconds: 10)),
        output: const RenderOutput.memory(),
      );
      job.addListener(() {
        if (job.progress.framesDone == 5) job.cancel();
      });
      try {
        await job.result;
      } catch (e) {
        return e;
      }
      return null;
    });
    expect(error, isA<RenderCancelledException>());
    expect(backend.indexes.length, lessThan(10));
    expect(backend.cancelled, isTrue);
  });

  testWidgets('waits for render holds before capturing', (
    WidgetTester tester,
  ) async {
    final VideoComposition c = VideoComposition(
      size: const Size(16, 16),
      fps: 10,
      duration: const Duration(milliseconds: 300),
      builder: (_, __) => const _SlowColor(),
    );
    await _run(
      tester,
      () => VideoRenderer.render(c, output: const RenderOutput.memory()),
    );
    // Every frame shows the loaded colour, never the placeholder.
    for (final Uint8List f in backend.frames) {
      expect(f.sublist(0, 4), <int>[0, 255, 0, 255]);
    }
  });

  testWidgets('a hold that never ends times out with its label', (
    WidgetTester tester,
  ) async {
    final VideoComposition c = VideoComposition(
      size: const Size(16, 16),
      duration: const Duration(milliseconds: 100),
      builder: (_, __) => const _StuckHold(),
    );
    final Object? error = await _run<Object?>(tester, () async {
      try {
        await VideoRenderer.render(
          c,
          output: const RenderOutput.memory(),
          settings:
              const RenderSettings(holdTimeout: Duration(milliseconds: 50)),
        );
      } catch (e) {
        return e;
      }
      return null;
    });
    expect(error, isA<RenderHoldTimeoutException>());
    expect((error! as RenderHoldTimeoutException).labels, <String>['forever']);
    expect(backend.cancelled, isTrue);
  });

  testWidgets('waits for images to load', (WidgetTester tester) async {
    final Uint8List png = await _run(tester, _redPng);
    final VideoComposition c = VideoComposition(
      size: const Size(16, 16),
      duration: const Duration(milliseconds: 100),
      builder: (_, __) => Image.memory(png, fit: BoxFit.fill),
    );
    await _run(
      tester,
      () => VideoRenderer.render(c, output: const RenderOutput.memory()),
    );
    for (final Uint8List f in backend.frames) {
      expect(f.sublist(0, 4), <int>[255, 0, 0, 255]);
    }
  });

  testWidgets('mixes WAV sound ahead of the frames', (
    WidgetTester tester,
  ) async {
    final Float32List samples = Float32List(48000)..fillRange(0, 48000, 0.5);
    final Uint8List wav = encodeWav(
      PcmAudio(sampleRate: 48000, channels: 1, samples: samples),
    );
    await _run(
      tester,
      () => VideoRenderer.render(
        _counter(audio: <AudioClip>[AudioClip(AudioSource.bytes(wav))]),
        output: const RenderOutput.memory(),
      ),
    );
    expect(backend.config!.audio!.sampleRate, 48000);
    expect(backend.config!.audio!.channels, 2);
    expect(backend.audioFrames, 48000);
    // Before frame i is encoded, sound past its time is already there.
    for (final MapEntry<int, int> e in backend.audioBeforeFrame.entries) {
      final int frameEnd = (e.key + 1) * 4800;
      expect(e.value, greaterThanOrEqualTo(frameEnd.clamp(0, 48000)));
    }
    expect(backend.audio.first[0], closeTo(0.5 * 32767, 1));
    expect(backend.decodeRequests, isEmpty, reason: 'WAV is decoded in Dart');
  });

  testWidgets('asks the backend for compressed sound, once per source', (
    WidgetTester tester,
  ) async {
    backend = FakeBackend(
      decoded: PcmAudio(
        sampleRate: 44100,
        channels: 2,
        samples: Float32List(44100 * 2),
      ),
    );
    FrameforgeBackend.instance = backend;
    final AudioSource mp3 = AudioSource.bytes(Uint8List(10), extension: 'mp3');
    await _run(
      tester,
      () => VideoRenderer.render(
        _counter(
          audio: <AudioClip>[
            AudioClip(mp3),
            AudioClip(mp3, start: const Duration(milliseconds: 500)),
          ],
        ),
        output: const RenderOutput.memory(),
      ),
    );
    expect(backend.decodeRequests, hasLength(1));
    expect(backend.decodeRequests.single.extension, 'mp3');
  });
}

class _SlowColor extends StatefulWidget {
  const _SlowColor();

  @override
  State<_SlowColor> createState() => _SlowColorState();
}

class _SlowColorState extends State<_SlowColor> {
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    final RenderHold hold = RenderHold.of(context, 'colour');
    Timer(const Duration(milliseconds: 20), () {
      if (mounted) setState(() => _loaded = true);
      hold.release();
    });
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: _loaded ? const Color(0xFF00FF00) : const Color(0xFFFF0000),
      );
}

class _StuckHold extends StatefulWidget {
  const _StuckHold();

  @override
  State<_StuckHold> createState() => _StuckHoldState();
}

class _StuckHoldState extends State<_StuckHold> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    RenderHold.of(context, 'forever');
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}

Future<Uint8List> _redPng() async {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    const ui.Rect.fromLTWH(0, 0, 4, 4),
    ui.Paint()..color = const Color(0xFFFF0000),
  );
  final ui.Image image = await recorder.endRecording().toImage(4, 4);
  final ByteData? data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}
