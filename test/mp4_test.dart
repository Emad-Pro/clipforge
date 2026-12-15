import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:frameforge/frameforge.dart';
import 'package:frameforge/frameforge_backend.dart';
import 'package:frameforge/src/mp4/mp4_muxer.dart' show aacAudioSpecificConfig;

/// An avcC record for High profile 4.0 with one tiny SPS and PPS.
final Uint8List _avcC = Uint8List.fromList(<int>[
  1,
  0x64,
  0,
  0x28,
  0xFF,
  0xE1,
  0,
  4,
  0x67,
  0x64,
  0,
  0x28,
  1,
  0,
  2,
  0x68,
  0xEE,
]);

int _find(Uint8List bytes, String type) {
  final List<int> code = type.codeUnits;
  outer:
  for (int i = 0; i + 4 <= bytes.length; i++) {
    for (int j = 0; j < 4; j++) {
      if (bytes[i + j] != code[j]) continue outer;
    }
    return i;
  }
  return -1;
}

void main() {
  test('AudioSpecificConfig for 48 kHz stereo AAC-LC', () {
    expect(aacAudioSpecificConfig(48000, 2), <int>[0x11, 0x90]);
    expect(aacAudioSpecificConfig(44100, 1), <int>[0x12, 0x08]);
    expect(() => aacAudioSpecificConfig(12345, 2), throwsArgumentError);
  });

  test('muxes video and AAC that Mp4Info reads back', () {
    final Mp4Muxer muxer = Mp4Muxer(
      width: 1280,
      height: 720,
      audioCodec: Mp4AudioCodec.aac,
    )..avcConfig = _avcC;
    for (int i = 0; i < 60; i++) {
      muxer.addVideo(
        Uint8List.fromList(List<int>.filled(100 + i, i)),
        timestampUs: (i * 1000000 / 30).round(),
        durationUs: 33333,
        isKey: i % 30 == 0,
      );
    }
    for (int i = 0; i < 94; i++) {
      muxer.addAudio(
        Uint8List.fromList(List<int>.filled(50, 0xA0)),
        timestampUs: (i * 1024 * 1000000 / 48000).round(),
        durationUs: 21333,
      );
    }
    final Uint8List file = muxer.finish();
    final Mp4Info info = Mp4Info.parse(file);
    expect(info.brand, 'isom');
    // The movie lasts as long as its longest track.
    expect(info.duration, const Duration(milliseconds: 2005));
    expect(info.tracks, hasLength(2));
    final Mp4Track video = info.video!;
    expect(video.codec, 'avc1');
    expect(video.width, 1280);
    expect(video.height, 720);
    expect(video.sampleCount, 60);
    expect(video.duration, const Duration(seconds: 2));
    expect(video.frameRate, closeTo(30, 0.01));
    final Mp4Track audio = info.audio!;
    expect(audio.codec, 'mp4a');
    expect(audio.sampleRate, 48000);
    expect(audio.channels, 2);
    expect(audio.sampleCount, 94);
    expect(audio.duration.inMilliseconds, closeTo(2005, 1));

    // Fast start: the index comes before the media.
    expect(_find(file, 'moov'), lessThan(_find(file, 'mdat')));
    // The first video sample sits where the chunk offset points.
    final int stco = _find(file, 'stco');
    final ByteData d = ByteData.sublistView(file);
    final int first = d.getUint32(stco + 12);
    expect(file.sublist(first, first + 100), List<int>.filled(100, 0));
    // Two key frames.
    final int stss = _find(file, 'stss');
    expect(d.getUint32(stss + 8), 2);
    expect(d.getUint32(stss + 12), 1);
    expect(d.getUint32(stss + 16), 31);
  });

  test('writes an Opus entry from an OpusHead', () {
    final Uint8List head = Uint8List.fromList(<int>[
      ...'OpusHead'.codeUnits, 1, 2, 0x38, 0x01, 0x80, 0xBB, 0, 0, 0, 0, 0, //
    ]);
    final Mp4Muxer muxer = Mp4Muxer(
      width: 16,
      height: 16,
      audioCodec: Mp4AudioCodec.opus,
    )
      ..avcConfig = _avcC
      ..audioConfig = head
      ..addVideo(Uint8List(4), timestampUs: 0, durationUs: 40000, isKey: true)
      ..addAudio(Uint8List(4), timestampUs: 0, durationUs: 20000);
    final Uint8List file = muxer.finish();
    expect(Mp4Info.parse(file).audio!.codec, 'Opus');
    final int dOps = _find(file, 'dOps');
    final ByteData d = ByteData.sublistView(file);
    expect(file[dOps + 5], 2); // channels
    expect(d.getUint16(dOps + 6), 312); // pre-skip, now big-endian
    expect(d.getUint32(dOps + 8), 48000);
  });

  test('refuses to finish without a decoder config or frames', () {
    expect(() => Mp4Muxer(width: 16, height: 16).finish(), throwsStateError);
    expect(
      () => (Mp4Muxer(width: 16, height: 16)..avcConfig = _avcC).finish(),
      throwsStateError,
    );
  });

  test('Mp4Info rejects files without an index', () {
    expect(() => Mp4Info.parse(Uint8List(16)), throwsFormatException);
  });
}
