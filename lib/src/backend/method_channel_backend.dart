import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../audio/pcm.dart';
import '../errors.dart';
import 'backend.dart';

/// Talks to the native encoders of Android, iOS, macOS and Windows.
class MethodChannelBackend extends FrameforgeBackend {
  /// Uses [channel], which tests can replace.
  MethodChannelBackend({
    this.channel = const MethodChannel('dev.frameforge/encoder'),
  });

  /// The channel to the native side.
  final MethodChannel channel;

  static const Set<TargetPlatform> _platforms = <TargetPlatform>{
    TargetPlatform.android,
    TargetPlatform.iOS,
    TargetPlatform.macOS,
    TargetPlatform.windows,
  };

  @override
  Future<String?> unsupportedReason() async {
    if (!_platforms.contains(defaultTargetPlatform)) {
      return 'frameforge has no video encoder for '
          '${defaultTargetPlatform.name} yet. Supported: Android, iOS, macOS, '
          'Windows and the web.';
    }
    try {
      return await channel.invokeMethod<String>('unsupportedReason');
    } on MissingPluginException {
      return 'The frameforge plugin is not registered. Stop the app and run '
          'it again (a hot restart does not load new plugins).';
    }
  }

  @override
  Future<EncoderSession> start(EncoderConfig config) async {
    if (config.outputPath == null) {
      throw ArgumentError('Native encoders need EncoderConfig.outputPath.');
    }
    final int? id = await _call<int>('start', config.toMap());
    return _NativeSession(this, id!);
  }

  @override
  Future<PcmAudio> decodeAudio(AudioInput input) async {
    String? path = input.path;
    File? temp;
    if (path == null) {
      final String ext = input.extension == null ? 'bin' : input.extension!;
      temp = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}'
        'frameforge_${DateTime.now().microsecondsSinceEpoch}.$ext',
      );
      await temp.writeAsBytes(input.bytes!, flush: true);
      path = temp.path;
    }
    try {
      final Map<Object?, Object?>? result;
      try {
        result = await channel.invokeMapMethod<Object?, Object?>(
          'decodeAudio',
          <String, Object?>{'path': path},
        );
      } on PlatformException catch (e) {
        throw AudioDecodeException(
          e.message ?? 'The platform could not decode the sound (${e.code}).',
          source: input.path ?? 'audio bytes',
        );
      }
      Uint8List data = result!['data']! as Uint8List;
      if (data.offsetInBytes.isOdd) data = Uint8List.fromList(data);
      final int rate = result['sampleRate']! as int;
      final int channels = result['channels']! as int;
      final Int16List samples = data.buffer.asInt16List(
        data.offsetInBytes,
        data.lengthInBytes ~/ 2,
      );
      return PcmAudio.fromInt16(samples, sampleRate: rate, channels: channels);
    } finally {
      if (temp != null) {
        try {
          await temp.delete();
        } on FileSystemException {
          // A leftover temp file is harmless.
        }
      }
    }
  }

  Future<T?> _call<T>(String method, Map<String, Object?> args) async {
    try {
      return await channel.invokeMethod<T>(method, args);
    } on PlatformException catch (e) {
      throw EncoderException(
        e.message ?? 'The platform encoder failed (${e.code}).',
        code: e.code,
      );
    } on MissingPluginException {
      throw const UnsupportedPlatformException(
        'The frameforge plugin is not registered. Stop the app and run it '
        'again (a hot restart does not load new plugins).',
      );
    }
  }
}

class _NativeSession implements EncoderSession {
  _NativeSession(this._backend, this._id);

  final MethodChannelBackend _backend;
  final int _id;

  @override
  Future<void> addFrame(Uint8List rgba, int index) =>
      _backend._call<void>('addFrame', <String, Object?>{
        'session': _id,
        'index': index,
        'data': rgba,
      });

  @override
  Future<void> addAudio(Int16List samples) =>
      _backend._call<void>('addAudio', <String, Object?>{
        'session': _id,
        'data': samples.buffer.asUint8List(
          samples.offsetInBytes,
          samples.lengthInBytes,
        ),
      });

  @override
  Future<EncodedVideo> finish() async {
    final Map<Object?, Object?>? result = await _backend
        ._call<Map<Object?, Object?>>(
            'finish', <String, Object?>{'session': _id});
    return EncodedVideo(
      path: result?['path'] as String?,
      encoderName: result?['encoder'] as String?,
      warnings: <String>[
        for (final Object? w
            in (result?['warnings'] as List<Object?>?) ?? <Object?>[])
          '$w',
      ],
    );
  }

  @override
  Future<void> cancel() =>
      _backend._call<void>('cancel', <String, Object?>{'session': _id});
}
