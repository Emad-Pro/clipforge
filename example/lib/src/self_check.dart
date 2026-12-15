import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:frameforge/frameforge.dart';
import 'package:frameforge/frameforge_backend.dart';

/// One line of the self-check report.
class CheckLine {
  const CheckLine(this.ok, this.text);

  final bool ok;
  final String text;
}

/// Renders a short video with sound on this device and checks the file.
///
/// Each line is also printed with a `FRAMEFORGE_CHECK` prefix, so that a
/// script driving a browser can read the result from the console.
Future<List<CheckLine>> runSelfCheck() async {
  final List<CheckLine> lines = <CheckLine>[];
  void add(bool ok, String text) {
    lines.add(CheckLine(ok, text));
    debugPrint('FRAMEFORGE_CHECK ${ok ? 'PASS' : 'FAIL'} $text');
  }

  try {
    final String? reason = await VideoRenderer.unsupportedReason();
    add(reason == null, reason ?? 'This device can encode H.264.');
    if (reason != null) return lines;

    const int rate = 44100;
    final Float32List tone = Float32List(rate);
    for (int i = 0; i < rate; i++) {
      tone[i] = 0.5 * math.sin(2 * math.pi * 440 * i / rate);
    }
    final Uint8List wav = encodeWav(
      PcmAudio(sampleRate: rate, channels: 1, samples: tone),
    );
    final VideoComposition composition = VideoComposition(
      size: const Size(320, 240),
      duration: const Duration(seconds: 1),
      audio: <AudioClip>[AudioClip(AudioSource.bytes(wav))],
      builder: (BuildContext context, VideoFrame f) =>
          ColoredBox(color: Color.fromARGB(255, f.frame * 8, 80, 160)),
    );
    final RenderResult result = await VideoRenderer.render(
      composition,
      output: const RenderOutput.memory(),
    );
    add(
        true,
        'Rendered ${result.frameCount} frames in '
        '${result.elapsed.inMilliseconds} ms with ${result.encoderName}.');
    for (final String w in result.warnings) {
      add(true, 'Note: $w');
    }

    // A file whose media bytes are zeros still has a valid index, so look
    // at the bytes themselves.
    final Uint8List bytes = result.bytes!;
    final int nonZero = bytes.where((int b) => b != 0).length;
    add(
      nonZero > bytes.length * 0.5,
      'MP4 of ${bytes.length} bytes, '
      '${(nonZero * 100 / bytes.length).round()}% non-zero.',
    );
    final Mp4Info info = Mp4Info.parse(result.bytes!);
    final Mp4Track? video = info.video;
    add(
      video != null &&
          video.width == 320 &&
          video.height == 240 &&
          video.sampleCount == 30,
      'Video track: $video',
    );
    final Mp4Track? audio = info.audio;
    add(
      audio != null && (audio.duration.inMilliseconds - 1000).abs() < 120,
      'Sound track: $audio',
    );

    final PcmAudio pcm = await FrameforgeBackend.instance.decodeAudio(
      AudioInput(bytes: result.bytes, extension: 'mp4'),
    );
    final int from = pcm.sampleRate ~/ 4;
    final int count = pcm.sampleRate ~/ 2;
    double sum = 0;
    for (int i = from; i < from + count; i++) {
      final double s = pcm.samples[i * pcm.channels];
      sum += s * s;
    }
    final double rms = math.sqrt(sum / count);
    add(
      (rms - 0.5 / math.sqrt2).abs() < 0.06,
      'Decoded the sound back: RMS ${rms.toStringAsFixed(3)} '
      '(expected 0.354).',
    );

    // A font from a URL. On the web the app's own assets are a same-origin
    // URL; elsewhere the asset loader stands in for the download.
    final VideoFont font = VideoFont('SelfCheckCairo', <FontSource>[
      if (kIsWeb)
        FontSource.network(
          Uri.base.resolve('assets/assets/fonts/Cairo-Regular.ttf'),
        )
      else
        const FontSource.asset('assets/fonts/Cairo-Regular.ttf'),
    ]);
    await font.load();
    add(font.isLoaded, 'Loaded a font at run time: $font.');
  } catch (e) {
    add(false, 'Error: $e');
  }
  final bool passed = lines.every((CheckLine l) => l.ok);
  debugPrint('FRAMEFORGE_CHECK_DONE ${passed ? 'PASS' : 'FAIL'}');
  return lines;
}

/// Shows the self-check, running it when the page opens.
class SelfCheckPage extends StatefulWidget {
  const SelfCheckPage({super.key});

  @override
  State<SelfCheckPage> createState() => _SelfCheckPageState();
}

class _SelfCheckPageState extends State<SelfCheckPage> {
  late final Future<List<CheckLine>> _lines = runSelfCheck();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Device check')),
      body: FutureBuilder<List<CheckLine>>(
        future: _lines,
        builder: (BuildContext context, AsyncSnapshot<List<CheckLine>> s) {
          if (!s.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: <Widget>[
              for (final CheckLine line in s.data!)
                ListTile(
                  leading: Icon(
                    line.ok ? Icons.check_circle : Icons.error,
                    color: line.ok ? Colors.greenAccent : Colors.redAccent,
                  ),
                  title: Text(line.text),
                ),
            ],
          );
        },
      ),
    );
  }
}
