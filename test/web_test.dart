@TestOn('browser')
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frameforge/frameforge.dart';
import 'package:frameforge/frameforge_backend.dart';

Uint8List _toneWav() {
  const int rate = 44100;
  final Float32List s = Float32List(rate);
  for (int i = 0; i < rate; i++) {
    s[i] = 0.5 * math.sin(2 * math.pi * 440 * i / rate);
  }
  return encodeWav(PcmAudio(sampleRate: rate, channels: 1, samples: s));
}

void main() {
  testWidgets('WebCodecs is available', (WidgetTester tester) async {
    final String? reason =
        await tester.runAsync<String?>(VideoRenderer.unsupportedReason);
    expect(reason, isNull);
  });

  testWidgets('renders an MP4 with sound in the browser', (
    WidgetTester tester,
  ) async {
    final VideoComposition c = VideoComposition(
      size: const Size(320, 240),
      duration: const Duration(seconds: 1),
      audio: <AudioClip>[AudioClip(AudioSource.bytes(_toneWav()))],
      builder: (BuildContext context, VideoFrame f) =>
          ColoredBox(color: Color.fromARGB(255, f.frame * 8, 64, 128)),
    );
    final RenderResult? result = await tester.runAsync(
      () => VideoRenderer.render(c, output: const RenderOutput.memory()),
    );
    // ignore: avoid_print
    print('web: $result ${result!.encoderName} ${result.warnings}');
    final Mp4Info info = Mp4Info.parse(result.bytes!);
    // ignore: avoid_print
    print('web: $info');
    expect(info.video!.width, 320);
    expect(info.video!.height, 240);
    expect(info.video!.sampleCount, 30);
    expect(info.video!.duration.inMilliseconds, closeTo(1000, 40));
    expect(info.audio, isNotNull);
    expect(info.audio!.duration.inMilliseconds, closeTo(1000, 100));

    // The browser decodes its own file back.
    final PcmAudio? pcm = await tester.runAsync(
      () => FrameforgeBackend.instance.decodeAudio(
        AudioInput(bytes: result.bytes, extension: 'mp4'),
      ),
    );
    expect(pcm!.duration.inMilliseconds, closeTo(1000, 120));
    double sum = 0;
    final int from = pcm.sampleRate ~/ 4;
    final int count = pcm.sampleRate ~/ 2;
    for (int i = from; i < from + count; i++) {
      final double v = pcm.samples[i * pcm.channels];
      sum += v * v;
    }
    expect(math.sqrt(sum / count), closeTo(0.5 / math.sqrt2, 0.06));
  });
}
