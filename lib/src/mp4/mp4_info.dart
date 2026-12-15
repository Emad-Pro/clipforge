import 'package:flutter/foundation.dart';

/// One track of an MP4 file, as read by [Mp4Info.parse].
@immutable
class Mp4Track {
  /// Describes a track.
  const Mp4Track({
    required this.kind,
    required this.codec,
    required this.sampleCount,
    required this.duration,
    this.width,
    this.height,
    this.sampleRate,
    this.channels,
  });

  /// The handler of the track: `vide` for video, `soun` for sound.
  final String kind;

  /// The sample entry of the track, such as `avc1`, `mp4a` or `Opus`.
  final String codec;

  /// Frames of video, or packets of sound.
  final int sampleCount;

  /// Length of the track.
  final Duration duration;

  /// Width in pixels, for video.
  final int? width;

  /// Height in pixels, for video.
  final int? height;

  /// Sample rate, for sound.
  final int? sampleRate;

  /// Channels, for sound.
  final int? channels;

  /// Whether this is a video track.
  bool get isVideo => kind == 'vide';

  /// Whether this is a sound track.
  bool get isAudio => kind == 'soun';

  /// Average frames per second, for video.
  double? get frameRate => duration.inMicroseconds == 0
      ? null
      : sampleCount * 1000000 / duration.inMicroseconds;

  @override
  String toString() => isVideo
      ? 'Mp4Track($codec ${width}x$height, $sampleCount frames, $duration)'
      : 'Mp4Track($codec ${sampleRate}Hz x$channels, $duration)';
}

/// The structure of an MP4 file: its length and its tracks.
///
/// Reads only the index of the file, not the media, so it is fast even on
/// long videos. Useful to check a render in tests:
///
/// ```dart
/// final info = Mp4Info.parse(result.bytes!);
/// expect(info.video!.width, 1080);
/// expect(info.audio, isNotNull);
/// ```
@immutable
class Mp4Info {
  /// Describes a file.
  const Mp4Info({
    required this.brand,
    required this.duration,
    required this.tracks,
  });

  /// Reads the boxes of [bytes].
  ///
  /// Throws a [FormatException] when [bytes] is not an MP4 file with a
  /// `moov` box.
  factory Mp4Info.parse(Uint8List bytes) {
    final ByteData data = ByteData.sublistView(bytes);
    String brand = '';
    Duration duration = Duration.zero;
    final List<Mp4Track> tracks = <Mp4Track>[];
    bool sawMoov = false;
    for (final _Box box in _children(data, 0, bytes.length)) {
      if (box.type == 'ftyp' && box.size >= 12) {
        brand = _fourcc(data, box.body);
      } else if (box.type == 'moov') {
        sawMoov = true;
        for (final _Box child in _children(data, box.body, box.end)) {
          if (child.type == 'mvhd') {
            duration = _mvhd(data, child);
          } else if (child.type == 'trak') {
            final Mp4Track? track = _trak(data, child);
            if (track != null) tracks.add(track);
          }
        }
      }
    }
    if (!sawMoov) {
      throw const FormatException('No moov box: not a complete MP4 file.');
    }
    return Mp4Info(brand: brand, duration: duration, tracks: tracks);
  }

  /// The major brand of the file, such as `isom` or `mp42`.
  final String brand;

  /// Length of the whole file.
  final Duration duration;

  /// The tracks, in file order.
  final List<Mp4Track> tracks;

  /// The first video track.
  Mp4Track? get video {
    for (final Mp4Track t in tracks) {
      if (t.isVideo) return t;
    }
    return null;
  }

  /// The first sound track.
  Mp4Track? get audio {
    for (final Mp4Track t in tracks) {
      if (t.isAudio) return t;
    }
    return null;
  }

  @override
  String toString() => 'Mp4Info($brand, $duration, $tracks)';
}

class _Box {
  const _Box(this.type, this.start, this.body, this.end);

  final String type;
  final int start;
  final int body;
  final int end;

  int get size => end - start;
}

Iterable<_Box> _children(ByteData data, int from, int to) sync* {
  int pos = from;
  while (pos + 8 <= to) {
    int size = data.getUint32(pos);
    final String type = _fourcc(data, pos + 4);
    int body = pos + 8;
    if (size == 1) {
      if (pos + 16 > to) return;
      size = data.getUint32(pos + 8) * 0x100000000 + data.getUint32(pos + 12);
      body = pos + 16;
    } else if (size == 0) {
      size = to - pos;
    }
    if (size < body - pos || pos + size > to) {
      throw FormatException('Box "$type" at $pos runs past its parent.');
    }
    yield _Box(type, pos, body, pos + size);
    pos += size;
  }
}

String _fourcc(ByteData data, int at) => String.fromCharCodes(<int>[
      data.getUint8(at),
      data.getUint8(at + 1),
      data.getUint8(at + 2),
      data.getUint8(at + 3),
    ]);

_Box? _find(ByteData data, _Box parent, String type, {int skip = 0}) {
  for (final _Box b in _children(data, parent.body + skip, parent.end)) {
    if (b.type == type) return b;
  }
  return null;
}

int _u64(ByteData data, int at) =>
    data.getUint32(at) * 0x100000000 + data.getUint32(at + 4);

Duration _scaled(int value, int timescale) => timescale == 0
    ? Duration.zero
    : Duration(microseconds: (value * 1000000 / timescale).round());

Duration _mvhd(ByteData data, _Box box) {
  final int version = data.getUint8(box.body);
  if (version == 1) {
    return _scaled(_u64(data, box.body + 24), data.getUint32(box.body + 20));
  }
  return _scaled(data.getUint32(box.body + 16), data.getUint32(box.body + 12));
}

Mp4Track? _trak(ByteData data, _Box trak) {
  final _Box? mdia = _find(data, trak, 'mdia');
  if (mdia == null) return null;
  final _Box? hdlr = _find(data, mdia, 'hdlr');
  final _Box? mdhd = _find(data, mdia, 'mdhd');
  final _Box? minf = _find(data, mdia, 'minf');
  final _Box? stbl = minf == null ? null : _find(data, minf, 'stbl');
  if (hdlr == null || mdhd == null || stbl == null) return null;

  final String kind = _fourcc(data, hdlr.body + 8);
  final int version = data.getUint8(mdhd.body);
  final Duration duration = version == 1
      ? _scaled(_u64(data, mdhd.body + 24), data.getUint32(mdhd.body + 20))
      : _scaled(data.getUint32(mdhd.body + 16), data.getUint32(mdhd.body + 12));

  String codec = '';
  int? width;
  int? height;
  int? sampleRate;
  int? channels;
  final _Box? stsd = _find(data, stbl, 'stsd');
  if (stsd != null) {
    // A full box with an entry count, then the sample entries.
    final List<_Box> entries =
        _children(data, stsd.body + 8, stsd.end).toList();
    if (entries.isNotEmpty) {
      final _Box entry = entries.first;
      codec = entry.type;
      if (kind == 'vide') {
        width = data.getUint16(entry.body + 24);
        height = data.getUint16(entry.body + 26);
      } else if (kind == 'soun') {
        channels = data.getUint16(entry.body + 16);
        sampleRate = data.getUint32(entry.body + 24) >> 16;
      }
    }
  }
  int sampleCount = 0;
  final _Box? stsz = _find(data, stbl, 'stsz');
  if (stsz != null) {
    sampleCount = data.getUint32(stsz.body + 8);
  } else {
    final _Box? stz2 = _find(data, stbl, 'stz2');
    if (stz2 != null) sampleCount = data.getUint32(stz2.body + 8);
  }
  return Mp4Track(
    kind: kind,
    codec: codec,
    sampleCount: sampleCount,
    duration: duration,
    width: width,
    height: height,
    sampleRate: sampleRate,
    channels: channels,
  );
}
