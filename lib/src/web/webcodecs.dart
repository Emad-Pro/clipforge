// Minimal bindings for the parts of WebCodecs and Web Audio that frameforge
// uses. They are written here, rather than taken from package:web, because
// package:web does not cover AudioEncoder and AudioData.
// ignore_for_file: public_member_api_docs

import 'dart:js_interop';

@JS('VideoEncoder')
extension type JSVideoEncoder._(JSObject _) implements JSObject {
  external factory JSVideoEncoder(JSObject init);
  external static JSPromise<JSObject> isConfigSupported(JSObject config);
  external void configure(JSObject config);
  external void encode(JSVideoFrame frame, [JSObject options]);
  external JSPromise<JSAny?> flush();
  external void close();
  external int get encodeQueueSize;
  external String get state;
}

@JS('AudioEncoder')
extension type JSAudioEncoder._(JSObject _) implements JSObject {
  external factory JSAudioEncoder(JSObject init);
  external static JSPromise<JSObject> isConfigSupported(JSObject config);
  external void configure(JSObject config);
  external void encode(JSAudioData data);
  external JSPromise<JSAny?> flush();
  external void close();
  external int get encodeQueueSize;
  external String get state;
}

@JS('VideoFrame')
extension type JSVideoFrame._(JSObject _) implements JSObject {
  external factory JSVideoFrame(JSAny data, JSObject init);
  external void close();
}

@JS('AudioData')
extension type JSAudioData._(JSObject _) implements JSObject {
  external factory JSAudioData(JSObject init);
  external void close();
}

/// An `EncodedVideoChunk` or `EncodedAudioChunk`.
extension type JSEncodedChunk._(JSObject _) implements JSObject {
  external String get type;
  external num get timestamp;
  external num? get duration;
  external int get byteLength;
  external void copyTo(JSUint8Array destination);
}

@JS('OfflineAudioContext')
extension type JSOfflineAudioContext._(JSObject _) implements JSObject {
  external factory JSOfflineAudioContext(int channels, int length, int rate);
  external JSPromise<JSAudioBuffer> decodeAudioData(JSArrayBuffer data);
}

extension type JSAudioBuffer._(JSObject _) implements JSObject {
  external int get numberOfChannels;
  external num get sampleRate;
  external int get length;
  external JSFloat32Array getChannelData(int channel);
}

@JS('isSecureContext')
external bool? get isSecureContext;
