import 'dart:typed_data';

import 'package:frameforge/frameforge_backend.dart';

/// Records what the renderer sends instead of encoding it.
class FakeBackend extends FrameforgeBackend {
  FakeBackend({this.unsupported, this.failAtFrame, this.decoded});

  final String? unsupported;
  final int? failAtFrame;
  final PcmAudio? decoded;

  EncoderConfig? config;
  final List<Uint8List> frames = <Uint8List>[];
  final List<int> indexes = <int>[];
  final List<Int16List> audio = <Int16List>[];

  /// Audio sample frames sent before each video frame, by frame index.
  final Map<int, int> audioBeforeFrame = <int, int>{};
  bool finished = false;
  bool cancelled = false;
  final List<AudioInput> decodeRequests = <AudioInput>[];

  int get audioFrames =>
      audio.fold(0, (int sum, Int16List s) => sum + s.length ~/ 2);

  @override
  Future<String?> unsupportedReason() async => unsupported;

  @override
  Future<EncoderSession> start(EncoderConfig config) async {
    this.config = config;
    return _FakeSession(this);
  }

  @override
  Future<PcmAudio> decodeAudio(AudioInput input) async {
    decodeRequests.add(input);
    final PcmAudio? d = decoded;
    if (d == null) throw StateError('no decoded audio configured');
    return d;
  }
}

class _FakeSession implements EncoderSession {
  _FakeSession(this.backend);

  final FakeBackend backend;

  @override
  Future<void> addFrame(Uint8List rgba, int index) async {
    if (index == backend.failAtFrame) {
      throw const EncoderException('boom', code: 'test');
    }
    backend.audioBeforeFrame[index] = backend.audioFrames;
    backend.frames.add(Uint8List.fromList(rgba));
    backend.indexes.add(index);
  }

  @override
  Future<void> addAudio(Int16List samples) async {
    backend.audio.add(Int16List.fromList(samples));
  }

  @override
  Future<EncodedVideo> finish() async {
    backend.finished = true;
    return EncodedVideo(bytes: Uint8List(4), encoderName: 'fake');
  }

  @override
  Future<void> cancel() async {
    backend.cancelled = true;
  }
}
