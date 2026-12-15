import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frameforge/frameforge.dart';
import 'package:frameforge/frameforge_backend.dart';
import 'package:frameforge/src/fonts/video_font.dart' show checkFontBytes;

import 'support/fake_backend.dart';

final Uint8List _cairo =
    File('example/assets/fonts/Cairo-Bold.ttf').readAsBytesSync();

Uint8List _header(List<int> first) =>
    Uint8List.fromList(<int>[...first, ...List<int>.filled(12, 0)]);

/// A composition that draws one big glyph in [family].
VideoComposition _glyph(String family, {List<VideoFont> fonts = const []}) =>
    VideoComposition(
      size: const Size(64, 64),
      fps: 10,
      duration: const Duration(milliseconds: 100),
      fonts: fonts,
      builder: (BuildContext context, VideoFrame f) => Center(
        child: Text(
          'g',
          style: TextStyle(fontFamily: family, fontSize: 48),
        ),
      ),
    );

void main() {
  group('checkFontBytes', () {
    test('accepts TrueType, OpenType and collections', () {
      expect(checkFontBytes(_header(<int>[0, 1, 0, 0])), isNull);
      expect(checkFontBytes(_header('OTTO'.codeUnits)), isNull);
      expect(checkFontBytes(_header('true'.codeUnits)), isNull);
      expect(checkFontBytes(_header('ttcf'.codeUnits)), isNull);
      expect(checkFontBytes(_cairo), isNull);
    });

    test('refuses web fonts and other files with a reason', () {
      expect(checkFontBytes(_header('wOF2'.codeUnits)), contains('WOFF'));
      expect(checkFontBytes(_header('wOFF'.codeUnits)), contains('WOFF'));
      expect(checkFontBytes(_header('%PDF'.codeUnits)), contains('not a TTF'));
      expect(checkFontBytes(Uint8List(3)), contains('too short'));
    });
  });

  group('VideoFont', () {
    test('compares by family and sources', () {
      const VideoFont a = VideoFont('A', <FontSource>[FontSource.file('x')]);
      const VideoFont b = VideoFont('A', <FontSource>[FontSource.file('x')]);
      const VideoFont c = VideoFont('A', <FontSource>[FontSource.file('y')]);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(c));
      expect(
        FontSource.network(Uri.parse('https://a/b.ttf')),
        FontSource.network(Uri.parse('https://a/b.ttf')),
      );
    });

    testWidgets('loads from bytes once', (WidgetTester tester) async {
      final VideoFont font =
          VideoFont('OnceCairo', <FontSource>[FontSource.bytes(_cairo)]);
      expect(font.isLoaded, isFalse);
      await tester.runAsync(font.load);
      expect(font.isLoaded, isTrue);
      expect(VideoFont.allLoaded(<VideoFont>[font]), isTrue);
      expect(identical(font.load(), font.load()), isTrue);
    });

    testWidgets('names the family and the file that failed, and can retry', (
      WidgetTester tester,
    ) async {
      final VideoFont font = VideoFont('Broken', <FontSource>[
        FontSource.bytes(_cairo),
        FontSource.bytes(_header('wOF2'.codeUnits)),
      ]);
      Object? error;
      await tester.runAsync(() async {
        try {
          await font.load();
        } catch (e) {
          error = e;
        }
      });
      expect(error, isA<FontLoadException>());
      final FontLoadException e = error! as FontLoadException;
      expect(e.family, 'Broken');
      expect(e.source, '16 bytes');
      expect(e.message, contains('WOFF'));
      expect(font.isLoaded, isFalse);

      Object? again;
      await tester.runAsync(() async {
        try {
          await font.load();
        } catch (e) {
          again = e;
        }
      });
      expect(again, isA<FontLoadException>(),
          reason: 'failures are not cached');
    });

    testWidgets('reports a missing file', (WidgetTester tester) async {
      const VideoFont font = VideoFont(
        'Missing',
        <FontSource>[FontSource.file('no/such/font.ttf')],
      );
      Object? error;
      await tester.runAsync(() async {
        try {
          await font.load();
        } catch (e) {
          error = e;
        }
      });
      expect(
        error,
        isA<FontLoadException>().having(
          (FontLoadException e) => e.source,
          'source',
          'file "no/such/font.ttf"',
        ),
      );
    });

    testWidgets('loads from an asset bundle', (WidgetTester tester) async {
      final VideoFont font = VideoFont('AssetCairo', <FontSource>[
        FontSource.asset('fonts/brand.ttf', bundle: _Bundle(_cairo)),
      ]);
      await tester.runAsync(font.load);
      expect(font.isLoaded, isTrue);
    });
  });

  group('rendering', () {
    late FakeBackend backend;
    setUp(() {
      backend = FakeBackend();
      FrameforgeBackend.instance = backend;
    });

    testWidgets('draws text with a font loaded at run time', (
      WidgetTester tester,
    ) async {
      Future<Uint8List> firstFrame(VideoComposition c) async {
        backend = FakeBackend();
        FrameforgeBackend.instance = backend;
        await tester.runAsync(
          () => VideoRenderer.render(c, output: const RenderOutput.memory()),
        );
        return backend.frames.first;
      }

      final Uint8List fallback = await firstFrame(_glyph('RenderCairo'));
      final Uint8List loaded = await firstFrame(_glyph(
        'RenderCairo',
        fonts: <VideoFont>[
          VideoFont('RenderCairo', <FontSource>[FontSource.bytes(_cairo)]),
        ],
      ));
      expect(loaded, isNot(fallback));
    });

    testWidgets('fails before encoding when a font cannot be loaded', (
      WidgetTester tester,
    ) async {
      Object? error;
      await tester.runAsync(() async {
        try {
          await VideoRenderer.render(
            _glyph('Nope', fonts: <VideoFont>[
              VideoFont('Nope', <FontSource>[FontSource.bytes(Uint8List(4))]),
            ]),
            output: const RenderOutput.memory(),
          );
        } catch (e) {
          error = e;
        }
      });
      expect(error, isA<FontLoadException>());
      expect(backend.config, isNull, reason: 'no encoder was started');
    });
  });

  testWidgets('the player waits for the fonts', (WidgetTester tester) async {
    final VideoFont font =
        VideoFont('PlayerCairo', <FontSource>[FontSource.bytes(_cairo)]);
    await tester.pumpWidget(MaterialApp(
      home: VideoCompositionPlayer(
        composition: _glyph('PlayerCairo', fonts: <VideoFont>[font]),
        autoplay: false,
        showControls: false,
      ),
    ));
    expect(find.byType(CompositionView), findsNothing);
    await tester.runAsync(font.load);
    await tester.pump();
    expect(find.byType(CompositionView), findsOneWidget);
    expect(find.text('g'), findsOneWidget);
  });

  // The test binding answers every HTTP request with 400; talk to a real
  // local server instead.
  test(
      'downloads a font over HTTP',
      () => HttpOverrides.runWithHttpOverrides(
            _downloadsAFont,
            _RealHttp(),
          ));
}

Future<void> _downloadsAFont() async {
  final HttpServer server =
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((HttpRequest request) {
    if (request.uri.path == '/brand.ttf') {
      request.response.add(_cairo);
    } else {
      request.response.statusCode = 404;
    }
    request.response.close();
  });
  addTearDown(server.close);
  final Uri base = Uri.parse('http://127.0.0.1:${server.port}');

  final VideoFont ok = VideoFont('NetCairo', <FontSource>[
    FontSource.network(base.resolve('/brand.ttf')),
  ]);
  await ok.load();
  expect(ok.isLoaded, isTrue);

  final VideoFont missing = VideoFont('NetMissing', <FontSource>[
    FontSource.network(base.resolve('/gone.ttf')),
  ]);
  await expectLater(
    missing.load(),
    throwsA(isA<FontLoadException>().having(
        (FontLoadException e) => e.message, 'message', contains('404'))),
  );
}

class _RealHttp extends HttpOverrides {}

class _Bundle extends CachingAssetBundle {
  _Bundle(this.bytes);

  final Uint8List bytes;

  @override
  Future<ByteData> load(String key) async => ByteData.sublistView(bytes);
}
