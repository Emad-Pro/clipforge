import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;
import 'dart:typed_data';

import '../audio/pcm.dart';
import '../backend/backend.dart';
import '../errors.dart';
import '../mp4/mp4_muxer.dart';
import 'webcodecs.dart';

JSObject _obj(Map<String, JSAny?> props) {
  final JSObject o = JSObject();
  props.forEach((String key, JSAny? value) {
    if (value != null) o.setProperty(key.toJS, value);
  });
  return o;
}

bool _has(String name) => globalContext.has(name);

String _errorText(JSAny? error) {
  if (error != null && error.isA<JSObject>()) {
    final JSObject object = error as JSObject;
    if (object.has('message')) {
      final JSAny? message = object.getProperty<JSAny?>('message'.toJS);
      if (message != null && message.isA<JSString>()) {
        return (message as JSString).toDart;
      }
    }
  }
  return error?.dartify()?.toString() ?? 'unknown error';
}

/// Encodes video with the browser's WebCodecs and writes the MP4 in Dart.
class WebCodecsBackend extends FrameforgeBackend {
  @override
  Future<String?> unsupportedReason() async {
    if (!_has('VideoEncoder') || !_has('VideoFrame')) {
      if (isSecureContext == false) {
        return 'WebCodecs needs a secure page: serve the app over https or '
            'from localhost.';
      }
      return 'This browser has no WebCodecs. Use a recent Chrome, Edge, '
          'Safari (16.4+) or Firefox (130+).';
    }
    final String? codec = await _pickVideoCodec(1280, 720, 30, true);
    if (codec == null) {
      return 'This browser has WebCodecs but no H.264 encoder.';
    }
    return null;
  }

  @override
  Future<EncoderSession> start(EncoderConfig config) async {
    final String? reason = await unsupportedReason();
    if (reason != null) throw UnsupportedPlatformException(reason);
    final _WebSession session = _WebSession(config);
    await session.open();
    return session;
  }

  @override
  Future<PcmAudio> decodeAudio(AudioInput input) async {
    final Uint8List? bytes = input.bytes;
    if (bytes == null) {
      throw const AudioDecodeException(
        'The web has no files: give the sound as an asset or as bytes.',
        source: 'file',
      );
    }
    if (!_has('OfflineAudioContext')) {
      throw const AudioDecodeException(
        'This browser has no Web Audio to decode sound.',
        source: 'audio bytes',
      );
    }
    // decodeAudioData takes ownership of the buffer, so give it a copy, made
    // on the JavaScript side: under WebAssembly, a Dart buffer converted
    // with toJS is not a plain ArrayBuffer that decodeAudioData accepts.
    // slice() copies just the bytes of the view into a fresh ArrayBuffer.
    final JSArrayBuffer copy = bytes.toJS
        .callMethod<JSUint8Array>('slice'.toJS)
        .getProperty<JSArrayBuffer>('buffer'.toJS);
    final JSOfflineAudioContext context = JSOfflineAudioContext(2, 1, 48000);
    final JSAudioBuffer buffer;
    try {
      buffer = await context.decodeAudioData(copy).toDart;
    } catch (e) {
      throw AudioDecodeException(
        'The browser could not decode the sound: $e',
        source: 'audio bytes',
      );
    }
    final int channels = buffer.numberOfChannels;
    final int frames = buffer.length;
    final Float32List out = Float32List(frames * channels);
    for (int c = 0; c < channels; c++) {
      final Float32List data = buffer.getChannelData(c).toDart;
      for (int i = 0; i < frames; i++) {
        out[i * channels + c] = data[i];
      }
    }
    return PcmAudio(
      sampleRate: buffer.sampleRate.round(),
      channels: channels,
      samples: out,
    );
  }
}

/// The H.264 level that fits [width] × [height] at [fps].
String _avcLevel(int width, int height, int fps) {
  final int frameMbs = ((width + 15) ~/ 16) * ((height + 15) ~/ 16);
  final int mbps = frameMbs * fps;
  const List<(int, int, int)> levels = <(int, int, int)>[
    (0x1F, 3600, 108000), // 3.1
    (0x20, 5120, 216000), // 3.2
    (0x28, 8192, 245760), // 4.0
    (0x2A, 8704, 522240), // 4.2
    (0x32, 22080, 589824), // 5.0
    (0x33, 36864, 983040), // 5.1
    (0x34, 36864, 2073600), // 5.2
  ];
  for (final (int id, int maxFs, int maxMbps) in levels) {
    if (frameMbs <= maxFs && mbps <= maxMbps) {
      return id.toRadixString(16).padLeft(2, '0').toUpperCase();
    }
  }
  return '34';
}

JSObject _videoConfig(String codec, EncoderConfig c, {bool? hardware}) =>
    _obj(<String, JSAny?>{
      'codec': codec.toJS,
      'width': c.width.toJS,
      'height': c.height.toJS,
      'bitrate': c.videoBitrate.toJS,
      'framerate': c.fps.toJS,
      'latencyMode': 'quality'.toJS,
      'hardwareAcceleration': (hardware ?? c.hardwareAcceleration
              ? 'no-preference'
              : 'prefer-software')
          .toJS,
      'avc': _obj(<String, JSAny?>{'format': 'avc'.toJS}),
    });

Future<bool> _supported(JSObject config, {required bool audio}) async {
  try {
    final JSObject support = audio
        ? await JSAudioEncoder.isConfigSupported(config).toDart
        : await JSVideoEncoder.isConfigSupported(config).toDart;
    return (support.getProperty<JSAny?>('supported'.toJS) as JSBoolean?)
            ?.toDart ??
        false;
  } catch (_) {
    return false;
  }
}

Future<String?> _pickVideoCodec(int w, int h, int fps, bool hardware) async {
  final String level = _avcLevel(w, h, fps);
  for (final String profile in <String>['6400', '4D00', '42E0']) {
    final String codec = 'avc1.$profile$level';
    final EncoderConfig probe = EncoderConfig(
      width: w,
      height: h,
      fps: fps,
      videoBitrate: 4000000,
      keyframeInterval: fps,
      hardwareAcceleration: hardware,
    );
    if (await _supported(_videoConfig(codec, probe), audio: false)) {
      return codec;
    }
  }
  return null;
}

class _WebSession implements EncoderSession {
  _WebSession(this.config);

  final EncoderConfig config;
  late final JSVideoEncoder _video;
  JSAudioEncoder? _audio;
  late final Mp4Muxer _muxer;
  FrameforgeException? _error;
  final List<String> _warnings = <String>[];
  int _audioFramesSent = 0;
  int? _firstAudioTimestamp;
  String _codec = '';

  void _fail(JSAny? error) => _failWith(_errorText(error));

  void _failWith(String reason) {
    _error ??= EncoderException('The browser encoder failed: $reason');
  }

  void _check() {
    final FrameforgeException? error = _error;
    if (error != null) throw error;
  }

  Future<void> open() async {
    final EncoderConfig c = config;
    final String? codec =
        await _pickVideoCodec(c.width, c.height, c.fps, c.hardwareAcceleration);
    if (codec == null) {
      throw EncoderException(
        'This browser cannot encode H.264 at ${c.width}x${c.height}.',
        code: 'unsupported_size',
      );
    }
    _codec = codec;

    Mp4AudioCodec? audioCodec;
    JSObject? audioConfig;
    final AudioEncoderConfig? a = c.audio;
    if (a != null) {
      if (!_has('AudioEncoder') || !_has('AudioData')) {
        _warnings.add('This browser cannot encode sound; the video is silent.');
      } else {
        for (final (Mp4AudioCodec kind, String name)
            in <(Mp4AudioCodec, String)>[
          (Mp4AudioCodec.aac, 'mp4a.40.2'),
          (Mp4AudioCodec.opus, 'opus'),
        ]) {
          final JSObject cfg = _obj(<String, JSAny?>{
            'codec': name.toJS,
            'sampleRate': a.sampleRate.toJS,
            'numberOfChannels': a.channels.toJS,
            'bitrate': a.bitrate.toJS,
          });
          if (await _supported(cfg, audio: true)) {
            audioCodec = kind;
            audioConfig = cfg;
            break;
          }
        }
        if (audioCodec == null) {
          _warnings.add('This browser has no AAC or Opus encoder; the video '
              'is silent.');
        } else if (audioCodec == Mp4AudioCodec.opus) {
          _warnings.add('This browser has no AAC encoder, so the sound is '
              'Opus. Some older players cannot play Opus in MP4.');
        }
      }
    }

    _muxer = Mp4Muxer(
      width: c.width,
      height: c.height,
      audioCodec: audioCodec,
      audioSampleRate: a?.sampleRate ?? 48000,
      audioChannels: a?.channels ?? 2,
    );

    _video = JSVideoEncoder(_obj(<String, JSAny?>{
      'output': _onVideo.toJS,
      'error': _fail.toJS,
    }));
    _video.configure(_videoConfig(codec, c));

    if (audioConfig != null) {
      final JSAudioEncoder audio = JSAudioEncoder(_obj(<String, JSAny?>{
        'output': _onAudio.toJS,
        'error': _fail.toJS,
      }));
      audio.configure(audioConfig);
      _audio = audio;
    }
  }

  Uint8List? _description(JSObject? metadata) {
    if (metadata == null) return null;
    final JSObject? decoderConfig =
        metadata.getProperty<JSAny?>('decoderConfig'.toJS) as JSObject?;
    if (decoderConfig == null) return null;
    final JSAny? description =
        decoderConfig.getProperty<JSAny?>('description'.toJS);
    if (description == null) return null;
    if (description.isA<JSArrayBuffer>()) {
      return Uint8List.fromList(
          (description as JSArrayBuffer).toDart.asUint8List());
    }
    if (description.isA<JSUint8Array>()) {
      return Uint8List.fromList((description as JSUint8Array).toDart);
    }
    // Another ArrayBufferView: read its bytes through a Uint8Array.
    final JSObject view = description as JSObject;
    final JSArrayBuffer buffer = view.getProperty<JSArrayBuffer>('buffer'.toJS);
    final int offset = view.getProperty<JSNumber>('byteOffset'.toJS).toDartInt;
    final int length = view.getProperty<JSNumber>('byteLength'.toJS).toDartInt;
    return Uint8List.fromList(
      buffer.toDart.asUint8List(offset, length),
    );
  }

  Uint8List _copy(JSEncodedChunk chunk) {
    // Under WebAssembly, toJS makes a JavaScript copy of a Dart list, so
    // copy into the JavaScript array and read it back from there.
    final JSUint8Array target = Uint8List(chunk.byteLength).toJS;
    chunk.copyTo(target);
    return target.toDart;
  }

  void _onVideo(JSEncodedChunk chunk, JSObject? metadata) {
    final Uint8List? description = _description(metadata);
    if (description != null) _muxer.avcConfig = description;
    final int frameUs = (1000000 / config.fps).round();
    _muxer.addVideo(
      _copy(chunk),
      timestampUs: chunk.timestamp.round(),
      durationUs: chunk.duration?.round() ?? frameUs,
      isKey: chunk.type == 'key',
    );
  }

  void _onAudio(JSEncodedChunk chunk, JSObject? metadata) {
    final Uint8List? description = _description(metadata);
    if (description != null) _muxer.audioConfig = description;
    final int ts = chunk.timestamp.round();
    final int first = _firstAudioTimestamp ??= ts;
    _muxer.addAudio(
      _copy(chunk),
      timestampUs: math.max(0, ts - first),
      durationUs: chunk.duration?.round() ??
          (1024 * 1000000 / (config.audio?.sampleRate ?? 48000)).round(),
    );
  }

  @override
  Future<void> addFrame(Uint8List rgba, int index) async {
    _check();
    final int ts = (index * 1000000 / config.fps).round();
    final int next = ((index + 1) * 1000000 / config.fps).round();
    final JSVideoFrame frame = JSVideoFrame(
      rgba.toJS,
      _obj(<String, JSAny?>{
        'format': 'RGBA'.toJS,
        'codedWidth': config.width.toJS,
        'codedHeight': config.height.toJS,
        'timestamp': ts.toJS,
        'duration': (next - ts).toJS,
      }),
    );
    try {
      _video.encode(
        frame,
        _obj(<String, JSAny?>{
          'keyFrame': (index % config.keyframeInterval == 0).toJS,
        }),
      );
    } finally {
      frame.close();
    }
    // Keep the encoder's queue short so memory stays flat.
    while (_video.encodeQueueSize > 4) {
      await Future<void>.delayed(const Duration(milliseconds: 2));
      _check();
    }
  }

  @override
  Future<void> addAudio(Int16List samples) async {
    _check();
    final JSAudioEncoder? audio = _audio;
    final AudioEncoderConfig? a = config.audio;
    if (audio == null || a == null) return;
    final int frames = samples.length ~/ a.channels;
    final JSAudioData data = JSAudioData(_obj(<String, JSAny?>{
      'format': 's16'.toJS,
      'sampleRate': a.sampleRate.toJS,
      'numberOfFrames': frames.toJS,
      'numberOfChannels': a.channels.toJS,
      'timestamp': (_audioFramesSent * 1000000 / a.sampleRate).round().toJS,
      'data': samples.toJS,
    }));
    try {
      audio.encode(data);
    } finally {
      data.close();
    }
    _audioFramesSent += frames;
  }

  @override
  Future<EncodedVideo> finish() async {
    _check();
    try {
      await _video.flush().toDart;
      await _audio?.flush().toDart;
    } catch (e) {
      _failWith('$e');
    }
    _check();
    _close();
    return EncodedVideo(
      bytes: _muxer.finish(),
      encoderName: 'WebCodecs $_codec',
      warnings: List<String>.unmodifiable(_warnings),
    );
  }

  @override
  Future<void> cancel() async => _close();

  void _close() {
    if (_video.state != 'closed') _video.close();
    final JSAudioEncoder? audio = _audio;
    if (audio != null && audio.state != 'closed') audio.close();
  }
}
