import 'dart:typed_data';

import 'pcm.dart';

/// Whether [bytes] start like a RIFF WAVE file.
bool looksLikeWav(Uint8List bytes) =>
    bytes.length >= 12 &&
    bytes[0] == 0x52 && // R
    bytes[1] == 0x49 && // I
    bytes[2] == 0x46 && // F
    bytes[3] == 0x46 && // F
    bytes[8] == 0x57 && // W
    bytes[9] == 0x41 && // A
    bytes[10] == 0x56 && // V
    bytes[11] == 0x45; // E

/// Reads a WAV file: integer PCM of 8, 16, 24 or 32 bits, or 32-bit float.
///
/// Throws a [FormatException] for anything else.
PcmAudio decodeWav(Uint8List bytes) {
  if (!looksLikeWav(bytes)) {
    throw const FormatException('Not a RIFF WAVE file.');
  }
  final ByteData data = ByteData.sublistView(bytes);
  int? format;
  int? channels;
  int? sampleRate;
  int? bits;
  int? dataOffset;
  int? dataLength;
  int pos = 12;
  while (pos + 8 <= bytes.length) {
    final String id = String.fromCharCodes(bytes, pos, pos + 4);
    final int size = data.getUint32(pos + 4, Endian.little);
    final int body = pos + 8;
    if (id == 'fmt ') {
      if (size < 16 || body + 16 > bytes.length) {
        throw const FormatException('The WAV fmt chunk is too short.');
      }
      format = data.getUint16(body, Endian.little);
      channels = data.getUint16(body + 2, Endian.little);
      sampleRate = data.getUint32(body + 4, Endian.little);
      bits = data.getUint16(body + 14, Endian.little);
      if (format == 0xFFFE && size >= 26) {
        // WAVE_FORMAT_EXTENSIBLE: the real format leads the sub-format GUID.
        format = data.getUint16(body + 24, Endian.little);
      }
    } else if (id == 'data') {
      dataOffset = body;
      // Streams written while recording may leave the size at 0 or -1.
      dataLength = size == 0 || size == 0xFFFFFFFF || body + size > bytes.length
          ? bytes.length - body
          : size;
      break;
    }
    pos = body + size + (size.isOdd ? 1 : 0);
  }
  if (format == null ||
      channels == null ||
      sampleRate == null ||
      bits == null) {
    throw const FormatException('The WAV file has no fmt chunk.');
  }
  if (dataOffset == null || dataLength == null) {
    throw const FormatException('The WAV file has no data chunk.');
  }
  if (channels < 1 || sampleRate < 1) {
    throw const FormatException('The WAV file has no channels.');
  }
  final int width = bits ~/ 8;
  final bool isFloat = format == 3 && bits == 32;
  final bool isInt =
      format == 1 && (bits == 8 || bits == 16 || bits == 24 || bits == 32);
  if (!isFloat && !isInt) {
    throw FormatException(
      'WAV format $format with $bits bits is not supported; use 8, 16, 24 '
      'or 32-bit PCM, or 32-bit float.',
    );
  }
  final int count = dataLength ~/ (width * channels) * channels;
  final Float32List out = Float32List(count);
  for (int i = 0; i < count; i++) {
    final int at = dataOffset + i * width;
    out[i] = switch (bits) {
      8 => (bytes[at] - 128) / 128.0,
      16 => data.getInt16(at, Endian.little) / 32768.0,
      24 => (((bytes[at + 2] << 24) | (bytes[at + 1] << 16) | (bytes[at] << 8))
                  .toSigned(32) >>
              8) /
          8388608.0,
      _ => isFloat
          ? data.getFloat32(at, Endian.little)
          : data.getInt32(at, Endian.little) / 2147483648.0,
    };
  }
  return PcmAudio(sampleRate: sampleRate, channels: channels, samples: out);
}

/// Writes [audio] as a 16-bit PCM WAV file.
Uint8List encodeWav(PcmAudio audio) {
  final int dataLength = audio.samples.length * 2;
  final ByteData out = ByteData(44 + dataLength);
  void tag(int at, String s) {
    for (int i = 0; i < 4; i++) {
      out.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  out.setUint32(4, 36 + dataLength, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  out.setUint32(16, 16, Endian.little);
  out.setUint16(20, 1, Endian.little);
  out.setUint16(22, audio.channels, Endian.little);
  out.setUint32(24, audio.sampleRate, Endian.little);
  out.setUint32(28, audio.sampleRate * audio.channels * 2, Endian.little);
  out.setUint16(32, audio.channels * 2, Endian.little);
  out.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  out.setUint32(40, dataLength, Endian.little);
  for (int i = 0; i < audio.samples.length; i++) {
    final double s = audio.samples[i].clamp(-1.0, 1.0);
    out.setInt16(44 + i * 2, (s * 32767).round(), Endian.little);
  }
  return out.buffer.asUint8List();
}
