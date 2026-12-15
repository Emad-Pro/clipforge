import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frameforge/frameforge.dart';
import 'package:frameforge/frameforge_backend.dart';
import 'package:integration_test/integration_test.dart';

/// One second of a 440 Hz tone, as a WAV file.
Uint8List _toneWav({double seconds = 1, int rate = 44100}) {
  final int frames = (seconds * rate).round();
  final Float32List samples = Float32List(frames);
  for (int i = 0; i < frames; i++) {
    samples[i] = 0.5 * math.sin(2 * math.pi * 440 * i / rate);
  }
  return encodeWav(PcmAudio(sampleRate: rate, channels: 1, samples: samples));
}

VideoComposition _composition({List<AudioClip> audio = const <AudioClip>[]}) =>
    VideoComposition(
      size: const Size(640, 360),
      duration: const Duration(seconds: 2),
      audio: audio,
      builder: (BuildContext context, VideoFrame f) => ColoredBox(
        color: Color.lerp(
          const Color(0xFF1E3A8A),
          const Color(0xFFF59E0B),
          f.progress,
        )!,
        child: Center(
          child: Text(
            'frame ${f.frame}',
            textDirection: TextDirection.ltr,
            style: const TextStyle(fontSize: 48, color: Color(0xFFFFFFFF)),
          ),
        ),
      ),
    );

String _tempFile(String name) =>
    '${Directory.systemTemp.path}${Platform.pathSeparator}$name';

double _rms(PcmAudio pcm, {required int from, required int count}) {
  double sum = 0;
  for (int i = from; i < from + count; i++) {
    final double s = pcm.samples[i * pcm.channels];
    sum += s * s;
  }
  return math.sqrt(sum / count);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the platform can encode', (WidgetTester tester) async {
    expect(await VideoRenderer.unsupportedReason(), isNull);
  });

  testWidgets('renders a silent MP4 to a file', (WidgetTester tester) async {
    final String path = _tempFile('frameforge_silent.mp4');
    final RenderResult result = await VideoRenderer.render(
      _composition(),
      output: RenderOutput.file(path),
    );
    debugPrint('silent: $result via ${result.encoderName}');
    expect(result.path, path);
    final Uint8List bytes = await File(path).readAsBytes();
    expect(result.size, bytes.length);
    final Mp4Info info = Mp4Info.parse(bytes);
    debugPrint('silent: $info');
    final Mp4Track video = info.video!;
    expect(video.codec, anyOf('avc1', 'avc3'));
    expect(video.width, 640);
    expect(video.height, 360);
    expect(video.sampleCount, 60);
    expect(video.duration.inMilliseconds, closeTo(2000, 40));
    expect(info.audio, isNull);
  });

  testWidgets('renders an MP4 with sound into memory', (
    WidgetTester tester,
  ) async {
    final RenderResult result = await VideoRenderer.render(
      _composition(
        audio: <AudioClip>[
          AudioClip(
            AudioSource.bytes(_toneWav()),
            start: const Duration(milliseconds: 500),
          ),
        ],
      ),
      output: const RenderOutput.memory(),
    );
    debugPrint('with sound: $result');
    expect(result.hasAudio, isTrue);
    final Mp4Info info = Mp4Info.parse(result.bytes!);
    debugPrint('with sound: $info');
    expect(info.video!.sampleCount, 60);
    final Mp4Track audio = info.audio!;
    expect(audio.codec, 'mp4a');
    expect(audio.sampleRate, 48000);
    expect(audio.channels, 2);
    expect(audio.duration.inMilliseconds, closeTo(2000, 100));

    // Decode the AAC back: silence first, then the tone, then silence.
    final String path = _tempFile('frameforge_sound.mp4');
    await File(path).writeAsBytes(result.bytes!);
    final PcmAudio pcm = await FrameforgeBackend.instance.decodeAudio(
      AudioInput(path: path),
    );
    final PcmAudio stereo = pcm.toStereo(48000);
    debugPrint('decoded: ${pcm.sampleRate} Hz x${pcm.channels}, '
        '${pcm.duration}');
    expect(stereo.duration.inMilliseconds, closeTo(2000, 100));
    // Allow for the encoder's start-up delay of up to ~50 ms.
    final double before = _rms(stereo, from: 2400, count: 14400);
    final double during = _rms(stereo, from: 36000, count: 24000);
    final double after = _rms(stereo, from: 79200, count: 9600);
    debugPrint('rms before $before during $during after $after');
    expect(before, lessThan(0.01));
    expect(during, closeTo(0.5 / math.sqrt2, 0.06));
    expect(after, lessThan(0.01));
  });

  testWidgets('cancel deletes the partial file', (WidgetTester tester) async {
    final String path = _tempFile('frameforge_cancel.mp4');
    final RenderJob job = VideoRenderer.start(
      _composition(),
      output: RenderOutput.file(path),
    );
    job.addListener(() {
      if (job.progress.framesDone == 10) job.cancel();
    });
    await expectLater(job.result, throwsA(isA<RenderCancelledException>()));
    expect(File(path).existsSync(), isFalse);
  });
}
