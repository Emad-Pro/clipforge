import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:frameforge/frameforge.dart';
import 'package:frameforge/src/audio/mixer.dart';

PcmAudio _tone({
  int rate = 48000,
  int channels = 1,
  double seconds = 1,
  double hz = 440,
  double amp = 0.5,
}) {
  final int frames = (rate * seconds).round();
  final Float32List s = Float32List(frames * channels);
  for (int i = 0; i < frames; i++) {
    final double v = amp * math.sin(2 * math.pi * hz * i / rate);
    for (int c = 0; c < channels; c++) {
      s[i * channels + c] = v;
    }
  }
  return PcmAudio(sampleRate: rate, channels: channels, samples: s);
}

PcmAudio _constant(double value, {int frames = 48000}) => PcmAudio(
      sampleRate: 48000,
      channels: 2,
      samples: Float32List(frames * 2)..fillRange(0, frames * 2, value),
    );

void main() {
  group('WAV', () {
    test('round-trips 16-bit PCM', () {
      final PcmAudio tone = _tone(channels: 2, seconds: 0.1);
      final PcmAudio back = decodeWav(encodeWav(tone));
      expect(back.sampleRate, 48000);
      expect(back.channels, 2);
      expect(back.frameCount, tone.frameCount);
      for (int i = 0; i < tone.samples.length; i += 97) {
        expect(back.samples[i], closeTo(tone.samples[i], 1 / 16000));
      }
    });

    Uint8List wav(int format, int bits, List<int> sampleBytes) {
      final ByteData d = ByteData(44 + sampleBytes.length);
      void tag(int at, String s) {
        for (int i = 0; i < 4; i++) {
          d.setUint8(at + i, s.codeUnitAt(i));
        }
      }

      tag(0, 'RIFF');
      d.setUint32(4, 36 + sampleBytes.length, Endian.little);
      tag(8, 'WAVE');
      tag(12, 'fmt ');
      d.setUint32(16, 16, Endian.little);
      d.setUint16(20, format, Endian.little);
      d.setUint16(22, 1, Endian.little);
      d.setUint32(24, 8000, Endian.little);
      d.setUint16(34, bits, Endian.little);
      tag(36, 'data');
      d.setUint32(40, sampleBytes.length, Endian.little);
      final Uint8List out = d.buffer.asUint8List();
      out.setRange(44, out.length, sampleBytes);
      return out;
    }

    test('reads 8, 24 and float samples', () {
      expect(decodeWav(wav(1, 8, <int>[0, 128, 255])).samples,
          <double>[-1, 0, 127 / 128]);
      final PcmAudio p24 =
          decodeWav(wav(1, 24, <int>[0x00, 0x00, 0x80, 0xFF, 0xFF, 0x7F]));
      expect(p24.samples[0], -1);
      expect(p24.samples[1], closeTo(1, 1e-6));
      final ByteData f = ByteData(4)..setFloat32(0, -0.25, Endian.little);
      expect(decodeWav(wav(3, 32, f.buffer.asUint8List())).samples,
          <double>[-0.25]);
    });

    test('rejects other formats', () {
      expect(() => decodeWav(Uint8List(20)), throwsFormatException);
      expect(() => decodeWav(wav(2, 4, <int>[0, 0])), throwsFormatException);
    });
  });

  group('PcmAudio.toStereo', () {
    test('copies mono to both sides', () {
      final PcmAudio s = _tone(seconds: 0.01).toStereo(48000);
      expect(s.channels, 2);
      expect(s.samples[20], s.samples[21]);
    });

    test('resamples and keeps the pitch', () {
      final PcmAudio up = _tone(rate: 44100, hz: 1000).toStereo(48000);
      expect(up.sampleRate, 48000);
      expect(up.frameCount, 48000);
      // Count rising zero crossings on the left channel: one per cycle.
      int crossings = 0;
      for (int i = 1; i < up.frameCount; i++) {
        if (up.samples[(i - 1) * 2] < 0 && up.samples[i * 2] >= 0) crossings++;
      }
      expect(crossings, inInclusiveRange(998, 1001));
    });

    test('folds surround into stereo', () {
      final Float32List six = Float32List(6)
        ..[0] = 0.1
        ..[1] = 0.2
        ..[2] = 0.4;
      final PcmAudio s = PcmAudio(sampleRate: 48000, channels: 6, samples: six)
          .toStereo(48000);
      expect(s.samples[0], closeTo(0.1 + 0.4 * 0.7071, 1e-6));
      expect(s.samples[1], closeTo(0.2 + 0.4 * 0.7071, 1e-6));
    });
  });

  group('AudioMixer', () {
    const AudioSource src = AudioSource.file('x.wav');

    test('places clips on the timeline with volume', () {
      final AudioMixer mixer = AudioMixer(
        <MixerTrack>[
          MixerTrack(
            const AudioClip(src,
                start: Duration(milliseconds: 500), volume: 0.5),
            _constant(0.5),
          ),
        ],
        frames: 96000,
      );
      final Int16List before = mixer.render(23999, 1);
      expect(before, <int>[0, 0]);
      final Int16List during = mixer.render(24000, 1);
      expect(during[0], closeTo(0.25 * 32767, 1));
      // The sound is 1 s long, so it ends at 1.5 s.
      expect(mixer.render(72000, 1), <int>[0, 0]);
    });

    test('trims, loops and cuts at the end of the video', () {
      final MixerTrack looped = MixerTrack(
        const AudioClip(src,
            loop: true, trimStart: Duration(milliseconds: 250)),
        _constant(0.3, frames: 4800),
      );
      final AudioMixer mixer = AudioMixer(<MixerTrack>[looped], frames: 48000);
      expect(mixer.render(40000, 1)[0], closeTo(0.3 * 32767, 1));
      expect(mixer.render(48000, 2), <int>[0, 0, 0, 0]);
    });

    test('fades in and out', () {
      final AudioMixer mixer = AudioMixer(
        <MixerTrack>[
          MixerTrack(
            const AudioClip(
              src,
              duration: Duration(seconds: 1),
              fadeIn: Duration(milliseconds: 100),
              fadeOut: Duration(milliseconds: 100),
            ),
            _constant(0.5, frames: 96000),
          ),
        ],
        frames: 96000,
      );
      expect(mixer.render(0, 1)[0], 0);
      expect(mixer.render(2400, 1)[0], closeTo(0.25 * 32767, 2));
      expect(mixer.render(24000, 1)[0], closeTo(0.5 * 32767, 1));
      expect(mixer.render(47999, 1)[0], 0);
      expect(mixer.render(48000, 1)[0], 0);
    });

    test('softens peaks instead of wrapping around', () {
      final AudioMixer mixer = AudioMixer(
        <MixerTrack>[
          MixerTrack(const AudioClip(src), _constant(0.9)),
          MixerTrack(const AudioClip(src), _constant(0.9)),
        ],
        frames: 48000,
      );
      final int v = mixer.render(10, 1)[0];
      expect(v, greaterThan(30000));
      expect(v, lessThanOrEqualTo(32767));
    });
  });
}
