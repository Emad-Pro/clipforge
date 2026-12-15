import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Where the sound of an [AudioClip] comes from.
///
/// WAV files are read by the package itself on every platform. Other
/// formats are decoded by the platform: MP3, AAC, M4A and the audio of MP4
/// files work everywhere; OGG, Opus and FLAC depend on the platform and
/// browser.
@immutable
sealed class AudioSource {
  const AudioSource();

  /// A sound in the app's assets, such as `assets/music.mp3`.
  const factory AudioSource.asset(String key, {AssetBundle? bundle}) =
      AssetAudioSource;

  /// A sound file on the device. Not available on the web.
  const factory AudioSource.file(String path) = FileAudioSource;

  /// A sound held in memory, for example downloaded with `http`.
  ///
  /// [extension] such as `mp3` or `m4a` helps platforms that pick a decoder
  /// from the file name.
  const factory AudioSource.bytes(Uint8List bytes, {String? extension}) =
      BytesAudioSource;

  /// A short name for error messages.
  String get describe;
}

/// An [AudioSource] read from the app's assets.
class AssetAudioSource extends AudioSource {
  /// Reads [key] from [bundle], or from [rootBundle] when it is null.
  const AssetAudioSource(this.key, {this.bundle});

  /// The asset's key, as listed in pubspec.yaml.
  final String key;

  /// The bundle to read from. Null uses [rootBundle].
  final AssetBundle? bundle;

  @override
  String get describe => 'asset "$key"';

  @override
  bool operator ==(Object other) =>
      other is AssetAudioSource && other.key == key && other.bundle == bundle;

  @override
  int get hashCode => Object.hash(key, bundle);
}

/// An [AudioSource] read from a file on the device.
class FileAudioSource extends AudioSource {
  /// Reads the file at [path].
  const FileAudioSource(this.path);

  /// Absolute path of the file.
  final String path;

  @override
  String get describe => 'file "$path"';

  @override
  bool operator ==(Object other) =>
      other is FileAudioSource && other.path == path;

  @override
  int get hashCode => path.hashCode;
}

/// An [AudioSource] held in memory.
class BytesAudioSource extends AudioSource {
  /// Uses [bytes] as the content of a sound file.
  const BytesAudioSource(this.bytes, {this.extension});

  /// The whole file, as it would be stored on disk.
  final Uint8List bytes;

  /// The file type, such as `mp3`, without a dot.
  final String? extension;

  @override
  String get describe =>
      '${bytes.length} bytes${extension == null ? '' : ' of $extension'}';
}

/// A sound placed on the timeline of a composition.
///
/// ```dart
/// VideoComposition(
///   ...
///   audio: [
///     AudioClip(
///       AudioSource.asset('assets/music.mp3'),
///       volume: 0.6,
///       fadeOut: const Duration(seconds: 2),
///       loop: true,
///     ),
///     AudioClip(
///       AudioSource.asset('assets/whoosh.wav'),
///       start: const Duration(milliseconds: 1500),
///     ),
///   ],
/// )
/// ```
///
/// Clips are mixed together and cut at the end of the video.
@immutable
class AudioClip {
  /// Plays [source] at [start] of the video.
  const AudioClip(
    this.source, {
    this.start = Duration.zero,
    this.trimStart = Duration.zero,
    this.duration,
    this.volume = 1.0,
    this.fadeIn = Duration.zero,
    this.fadeOut = Duration.zero,
    this.loop = false,
  }) : assert(volume >= 0, 'volume must not be negative');

  /// The sound to play.
  final AudioSource source;

  /// When the clip starts, from the start of the video.
  final Duration start;

  /// How much of the beginning of the sound to skip.
  final Duration trimStart;

  /// How long the clip plays. Null plays the sound to its end, or to the
  /// end of the video when [loop] is true.
  final Duration? duration;

  /// Loudness, where 1.0 keeps the sound as it is.
  final double volume;

  /// Time to rise from silence at the start of the clip.
  final Duration fadeIn;

  /// Time to fall to silence at the end of the clip.
  final Duration fadeOut;

  /// Whether the sound starts again when it ends.
  final bool loop;
}
