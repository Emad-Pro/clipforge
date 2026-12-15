import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

/// Uncompressed sound: interleaved 32-bit float samples between -1 and 1.
@immutable
class PcmAudio {
  /// Wraps [samples], which hold [channels] values per sample frame.
  const PcmAudio({
    required this.sampleRate,
    required this.channels,
    required this.samples,
  })  : assert(sampleRate > 0, 'sampleRate must be positive'),
        assert(channels > 0, 'channels must be positive'),
        assert(samples.length % channels == 0, 'incomplete sample frame');

  /// Builds float samples from interleaved signed 16-bit samples.
  factory PcmAudio.fromInt16(
    Int16List data, {
    required int sampleRate,
    required int channels,
  }) {
    final Float32List out = Float32List(data.length - data.length % channels);
    for (int i = 0; i < out.length; i++) {
      out[i] = data[i] / 32768.0;
    }
    return PcmAudio(sampleRate: sampleRate, channels: channels, samples: out);
  }

  /// Sample frames per second.
  final int sampleRate;

  /// Values per sample frame: 1 for mono, 2 for stereo.
  final int channels;

  /// The samples, channel by channel within each frame.
  final Float32List samples;

  /// Number of sample frames.
  int get frameCount => samples.length ~/ channels;

  /// Length of the sound.
  Duration get duration =>
      Duration(microseconds: (frameCount * 1000000 / sampleRate).round());

  /// This sound as stereo at [rate] sample frames per second.
  ///
  /// Mono is copied to both sides; more than two channels are folded into
  /// left and right. The rate is changed with cubic interpolation.
  PcmAudio toStereo(int rate) {
    final Float32List stereo = _stereo();
    if (rate == sampleRate) {
      return PcmAudio(sampleRate: rate, channels: 2, samples: stereo);
    }
    final int inFrames = stereo.length ~/ 2;
    final int outFrames = (inFrames * rate / sampleRate).round();
    final Float32List out = Float32List(outFrames * 2);
    final double step = sampleRate / rate;
    for (int i = 0; i < outFrames; i++) {
      final double pos = i * step;
      final int k = pos.floor();
      final double t = pos - k;
      for (int c = 0; c < 2; c++) {
        double at(int index) =>
            stereo[math.min(math.max(index, 0), inFrames - 1) * 2 + c];
        final double p0 = at(k - 1);
        final double p1 = at(k);
        final double p2 = at(k + 1);
        final double p3 = at(k + 2);
        // Catmull-Rom spline through the four neighbours.
        out[i * 2 + c] = p1 +
            0.5 *
                t *
                (p2 -
                    p0 +
                    t *
                        (2 * p0 -
                            5 * p1 +
                            4 * p2 -
                            p3 +
                            t * (3 * (p1 - p2) + p3 - p0)));
      }
    }
    return PcmAudio(sampleRate: rate, channels: 2, samples: out);
  }

  Float32List _stereo() {
    if (channels == 2) return samples;
    final int frames = frameCount;
    final Float32List out = Float32List(frames * 2);
    if (channels == 1) {
      for (int i = 0; i < frames; i++) {
        out[i * 2] = samples[i];
        out[i * 2 + 1] = samples[i];
      }
      return out;
    }
    // 5.1 and other layouts: front left and right, plus the centre (when
    // present) at -3 dB on both sides.
    final bool hasCentre = channels >= 3;
    for (int i = 0; i < frames; i++) {
      final int base = i * channels;
      final double centre = hasCentre ? samples[base + 2] * 0.7071 : 0;
      out[i * 2] = samples[base] + centre;
      out[i * 2 + 1] = samples[base + 1] + centre;
    }
    return out;
  }
}
