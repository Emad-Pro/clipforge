# frameforge

[![pub package](https://img.shields.io/pub/v/frameforge.svg)](https://pub.dev/packages/frameforge)
[![pub points](https://img.shields.io/pub/points/frameforge)](https://pub.dev/packages/frameforge/score)
[![CI](https://github.com/Emad-Pro/frameforge/actions/workflows/ci.yml/badge.svg)](https://github.com/Emad-Pro/frameforge/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

Render Flutter widgets into real MP4 videos, on the device. Describe a video
with widgets, preview it live, and export H.264 + AAC through the platform's
own encoder. No FFmpeg, no server, no screen recording.

![Frames from the example app, each one a Flutter widget tree](https://raw.githubusercontent.com/Emad-Pro/frameforge/main/doc/hero.png)

```dart
final composition = VideoComposition(
  size: const Size(1080, 1080),
  duration: const Duration(seconds: 3),
  builder: (context, frame) => Center(
    child: Transform.scale(
      scale: frame.spring(),
      child: const FlutterLogo(size: 400),
    ),
  ),
);

final result = await VideoRenderer.render(
  composition,
  output: RenderOutput.file('${dir.path}/logo.mp4'),
);
```

## Why frameforge

- **Widgets are the timeline.** Every frame is a normal widget tree built from
  a frame number, so text, layouts, `CustomPaint`, images, shaders and your own
  design system end up in the video exactly as they look in the app.
- **Deterministic.** Frames are drawn from the frame number, not the wall
  clock. The same composition gives the same video on every run and every
  device, however slow the device is.
- **Small apps stay small.** The encoder is the one already in the operating
  system or the browser. frameforge adds no native video library to your app.
- **Sound included.** Mix music and effects with start, trim, volume, fades and
  looping. WAV is decoded in Dart; MP3, AAC and M4A use the platform decoder.
- **Any font, at run time.** Load brand or user fonts from a file, bytes or a
  URL with `VideoFont`; no `pubspec.yaml` entry needed.
- **Right-to-left ready.** Arabic, Hebrew and any `TextDirection` and `Locale`
  work as they do in the rest of Flutter.

## Platform support

| Platform | Video | Audio | Minimum |
| --- | --- | --- | --- |
| Android | MediaCodec H.264, hardware first | AAC | API 24 |
| Windows | Media Foundation H.264, hardware first | AAC | Windows 10 |
| Web | WebCodecs H.264, muxed in Dart | AAC, or Opus where the browser has no AAC encoder | A browser with WebCodecs |
| iOS, macOS | Written, coming in a later release once tested on Apple hardware | | |
| Linux | Not yet | | |

On a platform without an encoder, `VideoRenderer.unsupportedReason()` returns
a sentence saying so; the preview player works everywhere.

The output is a standard `.mp4` that plays in browsers, on phones, in
messaging apps and in video editors.

## Install

```sh
flutter pub add frameforge
```

Rendering into the app's own directories needs no permissions and no platform
setup. Saving to the photo library or a shared folder is up to your app, for
example with a gallery or file-saver package.

## A composition

A `VideoComposition` is the whole video: its size in logical pixels, its frame
rate and duration, and a builder.

```dart
final story = VideoComposition(
  size: const Size(540, 960),       // rendered at scale 2: 1080×1920
  fps: 30,
  duration: const Duration(seconds: 8),
  background: const Color(0xFF14112B),
  builder: (context, frame) => const MyStory(),
);
```

Inside the tree, read the current frame with `VideoFrame.of(context)`:

```dart
final f = VideoFrame.of(context);

f.frame;      // 0 … frameCount - 1
f.seconds;    // the time in seconds
f.progress;   // 0.0 … 1.0 over the composition, or over the enclosing Sequence

// 0 → 1 between 0.5 s and 1.2 s, with a curve.
final fade = f.interval(
  const Duration(milliseconds: 500),
  const Duration(milliseconds: 1200),
  curve: Curves.easeOutCubic,
);

// A physical spring that settles on 1, starting after 300 ms.
final scale = f.spring(delay: const Duration(milliseconds: 300), damping: 12);

// Map a value through several ranges, like keyframes.
final opacity = interpolate(f.seconds, [0, 0.5, 7.5, 8], [0, 1, 1, 0]);
final color = interpolateColor(f.progress, [0, 1], [Colors.indigo, Colors.teal]);
```

`AnimationController`, implicit animations and other ticker-driven widgets do
not run inside a composition, on purpose: tickers follow the wall clock, which
would make the video depend on how fast the device renders. Drive every change
from the frame instead.

## The timeline

Timeline widgets give their children a local `VideoFrame`, so each scene can be
written as if it started at zero.

```dart
Stack(
  children: [
    const Background(),

    // Shown from 1 s to 4 s. Inside, frame 0 is the 1 s mark.
    Sequence(
      from: const Duration(seconds: 1),
      duration: const Duration(seconds: 3),
      child: const Headline(),
    ),

    // Repeats a 2 s animation for ever, or `times: 3`.
    Loop(period: const Duration(seconds: 2), child: const Pulse()),

    // Holds the pose its child has at 1.5 s.
    Freeze(at: const Duration(milliseconds: 1500), child: const Badge()),
  ],
)
```

`Series` plays scenes one after the other, with an optional transition:

```dart
const scenes = [
  SeriesEntry(duration: Duration(seconds: 3), child: Intro()),
  SeriesEntry(duration: Duration(seconds: 4), child: Stats()),
  SeriesEntry(duration: Duration(seconds: 3), child: Outro()),
];
const transition = SeriesTransition.fade(duration: Duration(milliseconds: 400));

VideoComposition(
  size: const Size(540, 960),
  duration: Series.lengthOf(scenes, transition: transition),
  builder: (context, frame) =>
      const Series(transition: transition, children: scenes),
);
```

The transitions are `none`, `fade`, `slide(direction: …)` and `zoom`. Extend
`SeriesTransition` to write your own.

## Sound

```dart
VideoComposition(
  // …
  audio: [
    AudioClip(
      AudioSource.asset('assets/music.mp3'),
      volume: 0.8,
      fadeOut: const Duration(seconds: 1),
      loop: true,
    ),
    AudioClip(
      AudioSource.asset('assets/whoosh.wav'),
      start: const Duration(milliseconds: 2400),
    ),
  ],
)
```

A source is an asset, a file path or bytes, as in
`AudioSource.bytes(data, extension: 'mp3')`. Clips are resampled to 48 kHz
stereo and mixed through a soft limiter, so loud overlaps do not clip. Each
source is decoded once, however many clips use it.

## Fonts

Fonts declared in `pubspec.yaml` work as anywhere in Flutter. For fonts that
are only known at run time, such as a brand font per customer, a font the user
picked or one from your server, list them in the composition:

```dart
VideoComposition(
  // …
  fonts: [
    VideoFont('Brand', [
      FontSource.network(Uri.parse('https://cdn.example.com/Brand-Regular.ttf')),
      FontSource.network(Uri.parse('https://cdn.example.com/Brand-Bold.ttf')),
    ]),
    VideoFont('Signature', [FontSource.file(pickedFile.path)]),
  ],
  builder: (context, frame) => const Text(
    'Thank you',
    style: TextStyle(fontFamily: 'Brand', fontWeight: FontWeight.bold),
  ),
)
```

A `FontSource` is an asset, a file, bytes or a URL. Give every weight and style
of a family as its own source under the same family name; Flutter picks the
file that matches the `TextStyle`. The renderer loads the fonts before the
first frame and the player before it shows the composition, so no frame ever
uses a fallback font. Each family is loaded once per app run.

Files must be TTF, OTF or TTC. WOFF and WOFF2 web fonts are refused with a
clear message: convert them first. On the web, a font URL must allow your
page's origin (CORS). Call `VideoFont.load()` yourself to load a font ahead of
time or to check a file the user picked.

## Preview

`VideoCompositionPlayer` plays a composition live in your app, with a scrubber,
play and pause, and frame-accurate seeking. The preview and the export draw the
same frames.

```dart
final controller = VideoCompositionController();

VideoCompositionPlayer(
  composition: story,
  controller: controller,   // optional: play(), pause(), seekTo(), loop
)
```

The preview is silent. The sound is in the exported file.

## Render

`VideoRenderer.render` returns when the video is written. `VideoRenderer.start`
returns a `RenderJob` that reports progress and can be cancelled.

```dart
final job = VideoRenderer.start(
  story,
  output: RenderOutput.file(path),       // or RenderOutput.memory()
  settings: const RenderSettings(
    scale: 2,                            // 540×960 becomes 1080×1920
    quality: VideoQuality.high,          // or videoBitrate: 8000000
  ),
);

job.addListener(() {
  final p = job.progress;
  print('${(p.fraction * 100).round()}%, '
      '${p.framesPerSecond.toStringAsFixed(1)} fps, '
      '${p.remaining?.inSeconds ?? '?'} s left');
});

final result = await job.result;   // path or bytes, size, encoderName, warnings
```

`job.cancel()` stops the render and deletes the partial file.

`RenderOutput.memory()` puts the MP4 in `result.bytes`. On the web it is the
only output: offer the bytes as a download or upload them.

Before you show an export button, ask whether this device can encode:

```dart
final reason = await VideoRenderer.unsupportedReason();
if (reason != null) showMessage(reason);   // a sentence you can show as is
```

### Waiting for data

The renderer waits for images to decode before it captures a frame. For any
other asynchronous work a frame needs, such as a font, a map tile or a file,
take a `RenderHold` and release it when the work is done:

```dart
final hold = RenderHold.of(context, 'chart data');
loadPoints().then((points) {
  if (mounted) setState(() => _points = points);
}).whenComplete(hold.release);
```

A hold that is never released fails the render after
`RenderSettings.holdTimeout`, and the error names the hold.

### Errors

Every failure is a `FrameforgeException`, a sealed class:

| Exception | When |
| --- | --- |
| `UnsupportedPlatformException` | This platform or browser has no H.264 encoder |
| `InvalidCompositionException` | The size is empty, odd or above 4096 pixels, or a file output is asked for on the web |
| `EncoderException` | The platform encoder failed; `code` says how |
| `AudioDecodeException` | A sound could not be read; `source` says which |
| `FontLoadException` | A font could not be read or is not TTF/OTF; `family` and `source` say which |
| `RenderHoldTimeoutException` | A `RenderHold` was never released |
| `RenderCancelledException` | `job.cancel()` was called |

## Performance

The example app in debug mode, on Windows 11 with a hardware encoder:

| Composition | Output | Frames | Time |
| --- | --- | --- | --- |
| Logo sting with sound | 1280×720 | 120 | 2.3 s |
| Arabic quote | 1080×1080 | 180 | 4.1 s |
| Year in review, with large gradients | 1080×1920 | 285 | 25.6 s |

Release builds are faster. Large blurs, gradients and shader masks cost the
most; the frame size matters more than the number of widgets.

## Platform notes

- **Web.** WebCodecs needs a secure context: HTTPS or `localhost`. Where the
  browser has no AAC encoder the sound is encoded as Opus, and where it has
  neither the video is written without sound and `result.warnings` says so.
  The JavaScript and WebAssembly builds both work.
- **Windows N and KN** editions ship without the Media Foundation codecs.
  There `unsupportedReason()` asks the user to install the Media Feature Pack.
- **Size.** Width and height must be even and between 16 and 4096 pixels after
  `scale`. Some phone encoders stop at 1920×1088.
- **iOS and macOS** encoders (AVAssetWriter) are in the repository and will be
  released once they are tested on Apple hardware.
- **Linux** has no encoder yet. Contributions are welcome.

## Example

The [example app](example/) has a gallery of compositions, a live preview,
quality settings, progress with cancel, and saving or downloading the result.

## العربية

**frameforge** بتحوّل أي Widget في Flutter لفيديو MP4 حقيقي على الجهاز نفسه،
من غير FFmpeg ولا سيرفر ولا تسجيل شاشة. بتوصف الفيديو بالـ widgets اللي
بتكتبها كل يوم، وتشوفه لايف جوه التطبيق، وبعدين تصدّره بالـ encoder الموجود
أصلاً في النظام. شغالة حالياً على Android وWindows والويب، وiOS وmacOS جايين في إصدار قريب.

- كل فريم بيتبني من رقمه، فالفيديو بيطلع **نفسه بالظبط** على أي جهاز مهما كانت سرعته.
- العربي والكتابة من اليمين لليسار شغالين زي باقي Flutter: حط
  `textDirection: TextDirection.rtl` و`locale: Locale('ar')` في الـ composition.
- تقدر تضيف موسيقى ومؤثرات صوتية، وتتحكم في توقيتها وعلوّ صوتها والـ fade.
- تقدر تضيف أي خط وقت التشغيل بـ `VideoFont`: من ملف اختاره المستخدم، أو من رابط،
  أو من bytes، من غير ما تكتبه في `pubspec.yaml`.

استخدامات: ملخص السنة لعملاء تطبيقك، وستوري إنجازات، وشهادات، وإعلانات
بتتعمل من بيانات حقيقية، ومقاطع ترحيب باسم كل مستخدم.

## License

MIT. See [LICENSE](LICENSE).
