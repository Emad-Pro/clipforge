import 'dart:math' as math;
import 'dart:typed_data';

import 'audio_clip.dart';
import 'pcm.dart';

/// Sample rate of every video's sound track.
const int kAudioSampleRate = 48000;

/// Channels of every video's sound track.
const int kAudioChannels = 2;

/// One [AudioClip] whose sound is decoded and ready to mix.
class MixerTrack {
  /// Prepares [clip] with its decoded [audio].
  MixerTrack(AudioClip clip, PcmAudio audio, {int rate = kAudioSampleRate})
      : _samples = audio.toStereo(rate).samples,
        _start = _frames(clip.start, rate),
        _trim = _frames(clip.trimStart, rate),
        _volume = clip.volume,
        _fadeIn = _frames(clip.fadeIn, rate),
        _fadeOut = _frames(clip.fadeOut, rate),
        _loop = clip.loop,
        _length = clip.duration == null ? null : _frames(clip.duration!, rate);

  final Float32List _samples;
  final int _start;
  final int _trim;
  final double _volume;
  final int _fadeIn;
  final int _fadeOut;
  final bool _loop;
  final int? _length;

  int get _sourceFrames => _samples.length ~/ 2;

  /// Sample frames this clip plays for, or null when it plays to the end of
  /// the video.
  int? get playLength {
    if (_length != null) return _length;
    if (_loop) return null;
    return math.max(0, _sourceFrames - _trim);
  }

  static int _frames(Duration d, int rate) =>
      (d.inMicroseconds * rate / 1000000).round();

  void _mixInto(Float32List out, int from, int count, int videoFrames) {
    final int source = _sourceFrames;
    if (source == 0 || _volume == 0) return;
    final int end = math.min(videoFrames, _start + (playLength ?? videoFrames));
    final int length = end - _start;
    if (length <= 0) return;
    final int a = math.max(from, _start);
    final int b = math.min(from + count, end);
    for (int p = a; p < b; p++) {
      final int local = p - _start;
      int src = _trim + local;
      if (_loop) {
        src %= source;
      } else if (src >= source) {
        break;
      }
      double gain = _volume;
      if (_fadeIn > 0 && local < _fadeIn) gain *= local / _fadeIn;
      final int left = length - local;
      if (_fadeOut > 0 && left <= _fadeOut) gain *= (left - 1) / _fadeOut;
      final int o = (p - from) * 2;
      out[o] += _samples[src * 2] * gain;
      out[o + 1] += _samples[src * 2 + 1] * gain;
    }
  }
}

/// Mixes the clips of a composition into one stereo track.
class AudioMixer {
  /// Mixes [tracks] into a sound [frames] sample frames long.
  AudioMixer(this.tracks, {required this.frames});

  /// The clips, ready to mix.
  final List<MixerTrack> tracks;

  /// Length of the mix in sample frames.
  final int frames;

  /// Signed 16-bit stereo samples from sample frame [from], [count] long.
  ///
  /// Samples past [frames] are silent. Peaks above full scale are softened
  /// rather than cut, so loud mixes distort less.
  Int16List render(int from, int count) {
    final Float32List mix = Float32List(count * 2);
    for (final MixerTrack t in tracks) {
      t._mixInto(mix, from, count, frames);
    }
    final Int16List out = Int16List(count * 2);
    for (int i = 0; i < mix.length; i++) {
      out[i] = (_soften(mix[i]) * 32767).round();
    }
    return out;
  }

  static double _soften(double x) {
    const double knee = 0.9;
    final double m = x.abs();
    if (m <= knee) return x;
    // Above the knee, ease towards 1.0 instead of clipping.
    final double over = (m - knee) / (1 - knee);
    final double y = knee + (1 - knee) * (over / (1 + over));
    return x.isNegative ? -y : y;
  }
}
