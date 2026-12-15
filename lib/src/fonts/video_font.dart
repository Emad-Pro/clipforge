/// @docImport '../core/composition.dart';
/// @docImport '../player/player.dart';
/// @docImport '../render/renderer.dart';
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../errors.dart';
import '../render/files.dart';

/// Where the bytes of a font file come from.
///
/// The file must be TrueType (`.ttf`), OpenType (`.otf`) or a TrueType
/// collection (`.ttc`). WOFF and WOFF2 web fonts are refused: convert them
/// to TTF first.
sealed class FontSource {
  const FontSource();

  /// A font bundled with the app as an asset, listed under `flutter: assets:`
  /// in `pubspec.yaml`. It does not have to be declared under `fonts:`.
  const factory FontSource.asset(String key, {AssetBundle? bundle}) =
      AssetFontSource;

  /// A font file on the device, for example one the user picked or the app
  /// downloaded earlier. Not available on the web.
  const factory FontSource.file(String path) = FileFontSource;

  /// A font already in memory.
  const factory FontSource.bytes(Uint8List bytes) = BytesFontSource;

  /// A font downloaded from [url] when it is first needed. On the web the
  /// server must allow the page's origin (CORS).
  const factory FontSource.network(Uri url) = NetworkFontSource;

  /// Describes the source in error messages, such as `asset "fonts/a.ttf"`.
  String get describe;
}

/// A font bundled as an asset. See [FontSource.asset].
class AssetFontSource extends FontSource {
  /// Creates the source.
  const AssetFontSource(this.key, {this.bundle});

  /// Asset key, such as `assets/fonts/Brand-Bold.ttf`.
  final String key;

  /// Bundle to load from; `rootBundle` when null.
  final AssetBundle? bundle;

  @override
  String get describe => 'asset "$key"';

  @override
  bool operator ==(Object other) =>
      other is AssetFontSource && other.key == key && other.bundle == bundle;

  @override
  int get hashCode => Object.hash(key, bundle);
}

/// A font file on the device. See [FontSource.file].
class FileFontSource extends FontSource {
  /// Creates the source.
  const FileFontSource(this.path);

  /// Path of the font file.
  final String path;

  @override
  String get describe => 'file "$path"';

  @override
  bool operator ==(Object other) =>
      other is FileFontSource && other.path == path;

  @override
  int get hashCode => path.hashCode;
}

/// A font in memory. See [FontSource.bytes].
class BytesFontSource extends FontSource {
  /// Creates the source.
  const BytesFontSource(this.bytes);

  /// Content of the font file.
  final Uint8List bytes;

  @override
  String get describe => '${bytes.length} bytes';
}

/// A font on the network. See [FontSource.network].
class NetworkFontSource extends FontSource {
  /// Creates the source.
  const NetworkFontSource(this.url);

  /// Address of the font file.
  final Uri url;

  @override
  String get describe => 'url "$url"';

  @override
  bool operator ==(Object other) =>
      other is NetworkFontSource && other.url == url;

  @override
  int get hashCode => url.hashCode;
}

/// A font family that a composition uses, loaded at run time.
///
/// Fonts declared in `pubspec.yaml` work without this. Use a `VideoFont` for
/// fonts that are only known at run time: one the user picked, one from your
/// server, or a brand font per customer.
///
/// ```dart
/// VideoComposition(
///   // …
///   fonts: [
///     VideoFont('Brand', [
///       FontSource.network(Uri.parse('https://example.com/Brand-Regular.ttf')),
///       FontSource.network(Uri.parse('https://example.com/Brand-Bold.ttf')),
///     ]),
///     VideoFont('Handwriting', [FontSource.file(pickedPath)]),
///   ],
///   builder: (context, frame) => const Text(
///     'Hello',
///     style: TextStyle(fontFamily: 'Brand', fontWeight: FontWeight.bold),
///   ),
/// )
/// ```
///
/// List every weight and style of a family as one source each, under the
/// same [family]: Flutter picks the file whose weight and style match the
/// `TextStyle`.
///
/// [VideoRenderer] loads the fonts of a composition before the first frame,
/// and `VideoCompositionPlayer` before it shows the composition. Each family
/// is loaded once per app run, however many compositions use it.
@immutable
class VideoFont {
  /// A family named [family] made of the font files in [sources].
  const VideoFont(this.family, this.sources);

  /// The name to use as `TextStyle.fontFamily`.
  final String family;

  /// The files of the family, one per weight or style.
  final List<FontSource> sources;

  static final Map<VideoFont, Future<void>> _loads =
      <VideoFont, Future<void>>{};
  static final Set<VideoFont> _loaded = <VideoFont>{};

  /// Whether [load] has completed for this font.
  bool get isLoaded => _loaded.contains(this);

  /// Loads the family so that text can use it.
  ///
  /// Completes at once when it is already loaded. Throws a
  /// [FontLoadException] when a file cannot be read or is not a font; a
  /// later call tries again.
  Future<void> load() => _loads[this] ??= _load().then(
        (_) {
          _loaded.add(this);
        },
        onError: (Object error, StackTrace stack) {
          _loads.remove(this);
          Error.throwWithStackTrace(error, stack);
        },
      );

  /// Loads all of [fonts] at the same time.
  static Future<void> loadAll(Iterable<VideoFont> fonts) =>
      Future.wait(fonts.map((VideoFont f) => f.load()), eagerError: true);

  /// Whether every font in [fonts] is loaded.
  static bool allLoaded(Iterable<VideoFont> fonts) =>
      fonts.every((VideoFont f) => f.isLoaded);

  Future<void> _load() async {
    if (family.trim().isEmpty) {
      throw FontLoadException(
        'A VideoFont needs a family name.',
        family: family,
        source: sources.isEmpty ? 'none' : sources.first.describe,
      );
    }
    if (sources.isEmpty) {
      throw FontLoadException(
        'The font family "$family" has no files.',
        family: family,
        source: 'none',
      );
    }
    final List<Uint8List> files =
        await Future.wait(sources.map(_read), eagerError: true);
    final FontLoader loader = FontLoader(family);
    for (final Uint8List bytes in files) {
      loader.addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }

  Future<Uint8List> _read(FontSource source) async {
    final Uint8List bytes;
    try {
      bytes = switch (source) {
        AssetFontSource(:final String key, :final AssetBundle? bundle) =>
          await _asset(bundle ?? rootBundle, key),
        FileFontSource(:final String path) => await readBytes(path),
        BytesFontSource(bytes: final Uint8List data) => data,
        NetworkFontSource(:final Uri url) => await fetchBytes(url),
      };
    } catch (e) {
      throw FontLoadException(
        'Could not read the font of "$family": $e',
        family: family,
        source: source.describe,
      );
    }
    final String? problem = checkFontBytes(bytes);
    if (problem != null) {
      throw FontLoadException(
        'The font of "$family" $problem',
        family: family,
        source: source.describe,
      );
    }
    return bytes;
  }

  static Future<Uint8List> _asset(AssetBundle bundle, String key) async {
    final ByteData data = await bundle.load(key);
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  @override
  bool operator ==(Object other) =>
      other is VideoFont &&
      other.family == family &&
      listEquals(other.sources, sources);

  @override
  int get hashCode => Object.hash(family, Object.hashAll(sources));

  @override
  String toString() => 'VideoFont($family, ${sources.length} files)';
}

/// Why [bytes] cannot be loaded as a font, or null when they look like one.
@visibleForTesting
String? checkFontBytes(Uint8List bytes) {
  if (bytes.length < 12) return 'is empty or too short to be a font.';
  final String tag = String.fromCharCodes(bytes.sublist(0, 4));
  final bool trueType =
      bytes[0] == 0 && bytes[1] == 1 && bytes[2] == 0 && bytes[3] == 0;
  if (trueType || tag == 'OTTO' || tag == 'true' || tag == 'ttcf') {
    return null;
  }
  if (tag == 'wOFF' || tag == 'wOF2') {
    return 'is a WOFF web font. Convert it to TTF or OTF.';
  }
  return 'is not a TTF, OTF or TTC file.';
}
