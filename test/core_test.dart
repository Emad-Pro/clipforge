import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frameforge/frameforge.dart';

void main() {
  group('VideoFrame', () {
    const VideoFrame f = VideoFrame(frame: 45, fps: 30, frameCount: 91);

    test('time, seconds and progress follow the frame', () {
      expect(f.time, const Duration(milliseconds: 1500));
      expect(f.seconds, 1.5);
      expect(f.progress, 0.5);
      expect(f.duration, const Duration(microseconds: 3033333));
      expect(const VideoFrame(frame: 0, fps: 30, frameCount: 1).progress, 1);
    });

    test('frameAt rounds to the nearest frame', () {
      expect(f.frameAt(const Duration(milliseconds: 1000)), 30);
      expect(f.frameAt(const Duration(milliseconds: 1016)), 30);
      expect(f.frameAt(const Duration(milliseconds: 1017)), 31);
    });

    test('interval clamps and applies the curve', () {
      expect(f.interval(Duration.zero, const Duration(seconds: 1)), 1);
      expect(
        f.interval(const Duration(seconds: 2), const Duration(seconds: 3)),
        0,
      );
      expect(f.interval(Duration.zero, const Duration(seconds: 3)), 0.5);
      expect(
        f.interval(
          Duration.zero,
          const Duration(seconds: 3),
          curve: Curves.easeIn,
        ),
        Curves.easeIn.transform(0.5),
      );
      // A zero-length interval is a step.
      expect(f.interval(f.time, f.time), 1);
    });
  });

  group('springValue', () {
    test('starts at from and settles at to', () {
      expect(springValue(0, from: 2, to: 5), 2);
      expect(springValue(3, from: 2, to: 5), closeTo(5, 0.01));
    });

    test('an underdamped spring overshoots, a critical one does not', () {
      double peak(double damping) {
        double max = 0;
        for (int i = 0; i < 300; i++) {
          final double v = springValue(i / 100, damping: damping);
          if (v > max) max = v;
        }
        return max;
      }

      expect(peak(10), greaterThan(1.05));
      expect(peak(20), lessThanOrEqualTo(1.0001)); // critical: 2*sqrt(100)
      expect(peak(40), lessThanOrEqualTo(1.0001));
    });

    test('VideoFrame.spring waits for its delay', () {
      const VideoFrame f = VideoFrame(frame: 15, fps: 30, frameCount: 90);
      expect(f.spring(delay: const Duration(seconds: 1)), 0);
      expect(f.spring(), greaterThan(0));
    });
  });

  group('interpolate', () {
    test('maps between segments', () {
      expect(interpolate(5, <double>[0, 10], <double>[0, 100]), 50);
      expect(
        interpolate(15, <double>[0, 10, 20], <double>[0, 100, 0]),
        50,
      );
    });

    test('extrapolates as asked', () {
      final List<double> i = <double>[0, 10];
      final List<double> o = <double>[0, 100];
      expect(interpolate(-5, i, o), 0);
      expect(interpolate(20, i, o), 100);
      expect(
        interpolate(20, i, o, right: Extrapolation.extend),
        200,
      );
      expect(interpolate(-5, i, o, left: Extrapolation.extend), -50);
      expect(interpolate(-5, i, o, left: Extrapolation.identity), -5);
    });

    test('applies the curve inside each segment', () {
      expect(
        interpolate(5, <double>[0, 10], <double>[0, 1], curve: Curves.easeIn),
        Curves.easeIn.transform(0.5),
      );
    });

    test('rejects bad ranges', () {
      expect(
        () => interpolate(0, <double>[0], <double>[0]),
        throwsArgumentError,
      );
      expect(
        () => interpolate(0, <double>[0, 1], <double>[0, 1, 2]),
        throwsArgumentError,
      );
      expect(
        () => interpolate(0, <double>[1, 0], <double>[0, 1]),
        throwsArgumentError,
      );
    });

    test('interpolates colors and offsets', () {
      expect(
        interpolateColor(
          5,
          <double>[0, 10],
          <Color>[const Color(0xFF000000), const Color(0xFFFFFFFF)],
        ),
        Color.lerp(const Color(0xFF000000), const Color(0xFFFFFFFF), 0.5),
      );
      expect(
        interpolateOffset(
          5,
          <double>[0, 10],
          <Offset>[Offset.zero, const Offset(10, 20)],
        ),
        const Offset(5, 10),
      );
    });
  });

  group('VideoComposition', () {
    test('counts frames and never returns zero', () {
      VideoComposition c(Duration d, int fps) => VideoComposition(
            size: const Size(100, 100),
            duration: d,
            fps: fps,
            builder: (_, __) => const SizedBox(),
          );
      expect(c(const Duration(seconds: 2), 30).frameCount, 60);
      expect(c(const Duration(milliseconds: 1), 30).frameCount, 1);
      expect(c(const Duration(milliseconds: 1500), 24).frameCount, 36);
    });

    for (final Locale? locale in <Locale?>[null, const Locale('ar')]) {
      testWidgets('keeps right-to-left text with locale $locale',
          (WidgetTester tester) async {
        TextDirection? seen;
        Locale? seenLocale;
        await tester.pumpWidget(
          CompositionView(
            composition: VideoComposition(
              size: const Size(100, 100),
              duration: const Duration(seconds: 1),
              textDirection: TextDirection.rtl,
              locale: locale,
              builder: (BuildContext context, _) {
                seen = Directionality.of(context);
                seenLocale = Localizations.maybeLocaleOf(context);
                return const SizedBox();
              },
            ),
            frame: ValueNotifier<int>(0),
          ),
        );
        expect(seen, TextDirection.rtl);
        if (locale != null) expect(seenLocale, locale);
      });
    }
  });
}
