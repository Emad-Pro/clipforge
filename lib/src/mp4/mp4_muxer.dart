import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'box_writer.dart';

/// Codec of the sound track of an [Mp4Muxer].
enum Mp4AudioCodec {
  /// AAC-LC, playable everywhere.
  aac,

  /// Opus, for browsers that cannot encode AAC.
  opus,
}

class _Sample {
  _Sample(this.data, this.timestampUs, this.durationUs, this.isKey);

  final Uint8List data;
  final int timestampUs;
  final int durationUs;
  final bool isKey;
  int offset = 0;
}

class _Track {
  _Track(this.id, this.timescale);

  final int id;
  final int timescale;
  final List<_Sample> samples = <_Sample>[];

  int ticks(int us) => (us * timescale / 1000000).round();

  /// Duration of each sample in track ticks, from the differences of the
  /// timestamps, so that rounding never drifts.
  List<int> durations() {
    final List<int> out = <int>[];
    for (int i = 0; i < samples.length; i++) {
      final int start = ticks(samples[i].timestampUs);
      final int end = i + 1 < samples.length
          ? ticks(samples[i + 1].timestampUs)
          : ticks(samples[i].timestampUs + samples[i].durationUs);
      out.add(math.max(1, end - start));
    }
    return out;
  }

  int totalTicks() => durations().fold(0, (int a, int b) => a + b);
}

/// Writes H.264 video and AAC or Opus sound into an MP4 file, in memory.
///
/// The browser's WebCodecs encoders give compressed samples but no file;
/// this muxer is what turns them into an MP4. It writes the index before
/// the media ("fast start"), so the video can play while it downloads.
class Mp4Muxer {
  /// Prepares a file with a video track of [width] × [height], and a sound
  /// track when [audioCodec] is set.
  Mp4Muxer({
    required this.width,
    required this.height,
    this.audioCodec,
    this.audioSampleRate = 48000,
    this.audioChannels = 2,
  })  : _video = _Track(1, 90000),
        _audio = audioCodec == null ? null : _Track(2, audioSampleRate);

  /// Width of the video in pixels.
  final int width;

  /// Height of the video in pixels.
  final int height;

  /// Codec of the sound track, or null for none.
  final Mp4AudioCodec? audioCodec;

  /// Sample rate of the sound track.
  final int audioSampleRate;

  /// Channels of the sound track.
  final int audioChannels;

  /// The `AVCDecoderConfigurationRecord` of the video: the `description`
  /// of WebCodecs' decoder config. Required before [finish].
  Uint8List? avcConfig;

  /// The `AudioSpecificConfig` of AAC, or the `OpusHead` of Opus, when the
  /// encoder gives one.
  Uint8List? audioConfig;

  final _Track _video;
  final _Track? _audio;

  /// Adds one encoded video frame, in decoding order.
  void addVideo(
    Uint8List data, {
    required int timestampUs,
    required int durationUs,
    required bool isKey,
  }) {
    _video.samples.add(_Sample(data, timestampUs, durationUs, isKey));
  }

  /// Adds one encoded sound frame, in order.
  void addAudio(
    Uint8List data, {
    required int timestampUs,
    required int durationUs,
  }) {
    final _Track? audio = _audio;
    if (audio == null) {
      throw StateError('This muxer has no sound track.');
    }
    audio.samples.add(_Sample(data, timestampUs, durationUs, true));
  }

  /// Writes the whole file.
  Uint8List finish() {
    if (avcConfig == null) {
      throw StateError('avcConfig is missing: no key frame was added.');
    }
    if (_video.samples.isEmpty) {
      throw StateError('The video has no frames.');
    }
    final List<_Sample> media = <_Sample>[
      ..._video.samples,
      ...?_audio?.samples,
    ]..sort((_Sample a, _Sample b) => a.timestampUs.compareTo(b.timestampUs));
    final int mediaBytes =
        media.fold(0, (int sum, _Sample s) => sum + s.data.length);

    final Uint8List ftyp = _ftyp();
    final bool large = mediaBytes + 16 > 0xFFFFFFFF;
    final int mdatHeader = large ? 16 : 8;

    // The index holds the media offsets, and the media follows the index:
    // size the index once, then write it with the real offsets.
    int moovSize = _moov(large).length;
    int cursor = ftyp.length + moovSize + mdatHeader;
    for (final _Sample s in media) {
      s.offset = cursor;
      cursor += s.data.length;
    }
    final Uint8List moov = _moov(large);
    assert(moov.length == moovSize, 'index size changed');
    moovSize = moov.length;

    final BoxWriter out = BoxWriter(cursor);
    out.bytes(ftyp);
    out.bytes(moov);
    if (large) {
      out.u32(1);
      out.fourcc('mdat');
      out.u64(mediaBytes + 16);
    } else {
      out.u32(mediaBytes + 8);
      out.fourcc('mdat');
    }
    for (final _Sample s in media) {
      out.bytes(s.data);
    }
    return out.takeBytes();
  }

  Uint8List _ftyp() {
    final BoxWriter w = BoxWriter(32);
    w.box('ftyp', () {
      w.fourcc('isom');
      w.u32(0x200);
      w.fourcc('isom');
      w.fourcc('iso2');
      w.fourcc('avc1');
      w.fourcc('mp41');
    });
    return w.takeBytes();
  }

  Uint8List _moov(bool large) {
    final BoxWriter w = BoxWriter(64 * 1024);
    final int videoMs = (_video.totalTicks() * 1000 / _video.timescale).round();
    final int audioMs = _audio == null
        ? 0
        : (_audio.totalTicks() * 1000 / _audio.timescale).round();
    w.box('moov', () {
      w.fullBox('mvhd', () {
        w.u32(0);
        w.u32(0);
        w.u32(1000);
        w.u32(math.max(videoMs, audioMs));
        w.u32(0x00010000);
        w.u16(0x0100);
        w.zeros(10);
        _matrix(w);
        w.zeros(24);
        w.u32(_audio == null ? 2 : 3);
      });
      _trak(w, _video, videoMs, large, isVideo: true);
      if (_audio != null) _trak(w, _audio, audioMs, large, isVideo: false);
    });
    return w.takeBytes();
  }

  void _trak(BoxWriter w, _Track t, int movieMs, bool large,
      {required bool isVideo}) {
    w.box('trak', () {
      w.fullBox(
        'tkhd',
        () {
          w.u32(0);
          w.u32(0);
          w.u32(t.id);
          w.u32(0);
          w.u32(movieMs);
          w.zeros(8);
          w.u16(0);
          w.u16(isVideo ? 0 : 1);
          w.u16(isVideo ? 0 : 0x0100);
          w.u16(0);
          _matrix(w);
          w.u32(isVideo ? width << 16 : 0);
          w.u32(isVideo ? height << 16 : 0);
        },
        flags: 3,
      );
      w.box('mdia', () {
        w.fullBox('mdhd', () {
          w.u32(0);
          w.u32(0);
          w.u32(t.timescale);
          w.u32(t.totalTicks());
          w.u16(0x55C4); // 'und'
          w.u16(0);
        });
        w.fullBox('hdlr', () {
          w.u32(0);
          w.fourcc(isVideo ? 'vide' : 'soun');
          w.zeros(12);
          w.bytes(utf8.encode(isVideo ? 'VideoHandler' : 'SoundHandler'));
          w.u8(0);
        });
        w.box('minf', () {
          if (isVideo) {
            w.fullBox('vmhd', () => w.zeros(8), flags: 1);
          } else {
            w.fullBox('smhd', () => w.zeros(4));
          }
          w.box('dinf', () {
            w.fullBox('dref', () {
              w.u32(1);
              w.fullBox('url ', () {}, flags: 1);
            });
          });
          w.box('stbl', () {
            w.fullBox('stsd', () {
              w.u32(1);
              if (isVideo) {
                _avc1(w);
              } else {
                _audioEntry(w);
              }
            });
            _stts(w, t.durations());
            if (isVideo) {
              w.fullBox('stss', () {
                final List<int> keys = <int>[
                  for (int i = 0; i < t.samples.length; i++)
                    if (t.samples[i].isKey) i + 1,
                ];
                w.u32(keys.length);
                keys.forEach(w.u32);
              });
            }
            w.fullBox('stsc', () {
              w.u32(1);
              w.u32(1);
              w.u32(1);
              w.u32(1);
            });
            w.fullBox('stsz', () {
              w.u32(0);
              w.u32(t.samples.length);
              for (final _Sample s in t.samples) {
                w.u32(s.data.length);
              }
            });
            w.fullBox(large ? 'co64' : 'stco', () {
              w.u32(t.samples.length);
              for (final _Sample s in t.samples) {
                large ? w.u64(s.offset) : w.u32(s.offset);
              }
            });
          });
        });
      });
    });
  }

  void _stts(BoxWriter w, List<int> durations) {
    final List<List<int>> runs = <List<int>>[];
    for (final int d in durations) {
      if (runs.isNotEmpty && runs.last[1] == d) {
        runs.last[0]++;
      } else {
        runs.add(<int>[1, d]);
      }
    }
    w.fullBox('stts', () {
      w.u32(runs.length);
      for (final List<int> r in runs) {
        w.u32(r[0]);
        w.u32(r[1]);
      }
    });
  }

  void _avc1(BoxWriter w) {
    w.box('avc1', () {
      w.zeros(6);
      w.u16(1);
      w.zeros(16);
      w.u16(width);
      w.u16(height);
      w.u32(0x00480000);
      w.u32(0x00480000);
      w.u32(0);
      w.u16(1);
      w.zeros(32);
      w.u16(0x0018);
      w.u16(0xFFFF);
      w.box('avcC', () => w.bytes(avcConfig!));
    });
  }

  void _audioEntry(BoxWriter w) {
    final bool opus = audioCodec == Mp4AudioCodec.opus;
    w.box(opus ? 'Opus' : 'mp4a', () {
      w.zeros(6);
      w.u16(1);
      w.zeros(8);
      w.u16(audioChannels);
      w.u16(16);
      w.u32(0);
      w.u32((opus ? 48000 : audioSampleRate) << 16);
      if (opus) {
        _dOps(w);
      } else {
        _esds(w);
      }
    });
  }

  void _esds(BoxWriter w) {
    final Uint8List asc =
        audioConfig ?? aacAudioSpecificConfig(audioSampleRate, audioChannels);
    void descriptor(int tag, int length) {
      w.u8(tag);
      w.u8(0x80);
      w.u8(0x80);
      w.u8(0x80);
      w.u8(length);
    }

    final int decoderSpecific = 5 + asc.length;
    final int decoderConfig = 13 + decoderSpecific;
    const int slConfig = 5 + 1;
    w.fullBox('esds', () {
      descriptor(0x03, 3 + 5 + decoderConfig + slConfig);
      w.u16(0); // ES_ID
      w.u8(0); // flags
      descriptor(0x04, decoderConfig);
      w.u8(0x40); // MPEG-4 audio
      w.u8(0x15); // audio stream
      w.u24(0);
      w.u32(0);
      w.u32(0);
      descriptor(0x05, asc.length);
      w.bytes(asc);
      descriptor(0x06, 1);
      w.u8(0x02);
    });
  }

  void _dOps(BoxWriter w) {
    int channels = audioChannels;
    int preSkip = 3840;
    int inputRate = audioSampleRate;
    int gain = 0;
    final Uint8List? head = audioConfig;
    if (head != null &&
        head.length >= 19 &&
        String.fromCharCodes(head, 0, 8) == 'OpusHead') {
      final ByteData d = ByteData.sublistView(head);
      channels = head[9];
      preSkip = d.getUint16(10, Endian.little);
      inputRate = d.getUint32(12, Endian.little);
      gain = d.getInt16(16, Endian.little);
    }
    w.box('dOps', () {
      w.u8(0);
      w.u8(channels);
      w.u16(preSkip);
      w.u32(inputRate);
      w.u16(gain & 0xFFFF);
      w.u8(0);
    });
  }

  static void _matrix(BoxWriter w) {
    w.u32(0x00010000);
    w.u32(0);
    w.u32(0);
    w.u32(0);
    w.u32(0x00010000);
    w.u32(0);
    w.u32(0);
    w.u32(0);
    w.u32(0x40000000);
  }
}

/// The two-byte `AudioSpecificConfig` of AAC-LC at [sampleRate] with
/// [channels].
Uint8List aacAudioSpecificConfig(int sampleRate, int channels) {
  const List<int> rates = <int>[
    96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000,
    11025, 8000, 7350, //
  ];
  final int index = rates.indexOf(sampleRate);
  if (index < 0) {
    throw ArgumentError.value(sampleRate, 'sampleRate', 'not an AAC rate');
  }
  const int objectType = 2; // AAC-LC
  return Uint8List.fromList(<int>[
    (objectType << 3) | (index >> 1),
    ((index & 1) << 7) | (channels << 3),
  ]);
}
