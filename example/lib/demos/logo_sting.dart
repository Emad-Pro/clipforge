import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:frameforge/frameforge.dart';

/// A 16:9 logo sting with a sound track that is synthesised in Dart, so
/// the example ships no audio files.
VideoComposition logoSting() => VideoComposition(
      size: const Size(640, 360),
      duration: const Duration(seconds: 4),
      background: const Color(0xFF02040A),
      audio: <AudioClip>[
        AudioClip(
          AudioSource.bytes(_chime(), extension: 'wav'),
          start: const Duration(milliseconds: 150),
          fadeOut: const Duration(milliseconds: 600),
        ),
      ],
      builder: (BuildContext context, VideoFrame frame) => const _Sting(),
    );

class _Sting extends StatelessWidget {
  const _Sting();

  @override
  Widget build(BuildContext context) {
    final VideoFrame f = VideoFrame.of(context);
    final double logo =
        f.spring(delay: const Duration(milliseconds: 150), damping: 9);
    final double turn = f.interval(
      const Duration(milliseconds: 150),
      const Duration(milliseconds: 1100),
      curve: Curves.easeOutBack,
    );
    final double slide = f.interval(
      const Duration(milliseconds: 1000),
      const Duration(milliseconds: 1800),
      curve: Curves.easeOutCubic,
    );
    final double spacing = interpolate(slide, <double>[0, 1], <double>[18, 2]);
    final double ring = f.interval(
      const Duration(milliseconds: 150),
      const Duration(milliseconds: 1400),
      curve: Curves.easeOutCubic,
    );
    return Stack(
      alignment: Alignment.center,
      children: <Widget>[
        // A ring that expands behind the logo as it lands.
        Opacity(
          opacity: (1 - ring) * 0.8,
          child: Container(
            width: 80 + 520 * ring,
            height: 80 + 520 * ring,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xFF54C5F8), width: 2),
            ),
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Transform.rotate(
              angle: (1 - turn) * -math.pi,
              child: Transform.scale(
                scale: logo,
                child: const FlutterLogo(size: 110),
              ),
            ),
            ClipRect(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                widthFactor: slide,
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(start: 22),
                  child: Opacity(
                    opacity: slide,
                    child: Text(
                      'frameforge',
                      style: TextStyle(
                        fontSize: 64,
                        fontWeight: FontWeight.w300,
                        color: Colors.white,
                        letterSpacing: spacing,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        Positioned(
          bottom: 56,
          child: Opacity(
            opacity: f.interval(
              const Duration(milliseconds: 1800),
              const Duration(milliseconds: 2400),
            ),
            child: const Text(
              'widgets in, video out',
              style: TextStyle(
                  fontSize: 20, color: Colors.white54, letterSpacing: 3),
            ),
          ),
        ),
      ],
    );
  }
}

/// A soft three-note chime with a low swell, as a WAV file.
Uint8List _chime() {
  const int rate = 48000;
  const double seconds = 3.6;
  final int frames = (rate * seconds).round();
  final Float32List samples = Float32List(frames * 2);
  const List<(double, double)> notes = <(double, double)>[
    (0.0, 523.25), // C5
    (0.12, 659.25), // E5
    (0.24, 783.99), // G5
  ];
  for (int i = 0; i < frames; i++) {
    final double t = i / rate;
    double v = 0;
    for (final (double start, double hz) in notes) {
      final double local = t - start;
      if (local < 0) continue;
      final double envelope =
          math.min(1, local / 0.01) * math.exp(-local * 1.6);
      v += 0.18 *
          envelope *
          (math.sin(2 * math.pi * hz * local) +
              0.3 * math.sin(4 * math.pi * hz * local));
    }
    // A low swell under the chime.
    final double swell = math.sin(math.pi * math.min(1, t / seconds));
    v += 0.12 * swell * math.sin(2 * math.pi * 130.81 * t);
    // A slight stereo spread.
    samples[i * 2] = v * 0.95;
    samples[i * 2 + 1] = v;
  }
  return encodeWav(PcmAudio(sampleRate: rate, channels: 2, samples: samples));
}
