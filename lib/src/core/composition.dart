/// @docImport '../render/renderer.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../audio/audio_clip.dart';
import '../fonts/video_font.dart';
import 'render_hold.dart';
import 'video_frame.dart';

/// Builds the picture of one frame of a composition.
///
/// [frame] is the same object that [VideoFrame.of] returns below this
/// builder.
typedef VideoFrameBuilder = Widget Function(
  BuildContext context,
  VideoFrame frame,
);

/// A video described with Flutter widgets.
///
/// A composition has a size, a frame rate and a duration, and a [builder]
/// that turns a frame number into widgets. Render it to an MP4 file with
/// [VideoRenderer], or show it in the app with `VideoCompositionPlayer`.
///
/// ```dart
/// final intro = VideoComposition(
///   size: const Size(1080, 1920),
///   fps: 30,
///   duration: const Duration(seconds: 4),
///   builder: (context, frame) => Center(
///     child: Opacity(
///       opacity: frame.interval(Duration.zero, const Duration(seconds: 1)),
///       child: const Text('Hello'),
///     ),
///   ),
/// );
/// ```
///
/// Animate from the frame, never from the clock. A composition is built
/// offscreen as fast as the device can draw, so an `AnimationController`,
/// an implicit animation or a `Ticker` would not follow the video's time.
/// Tickers below a composition are muted for that reason.
@immutable
class VideoComposition {
  /// Creates a composition.
  ///
  /// [size] is in logical pixels. The rendered video is [size] times the
  /// `scale` of the render, and both of its sides must be even numbers.
  const VideoComposition({
    required this.size,
    required this.duration,
    required this.builder,
    this.fps = 30,
    this.background = const Color(0xFF000000),
    this.textDirection = TextDirection.ltr,
    this.locale,
    this.audio = const <AudioClip>[],
    this.fonts = const <VideoFont>[],
  }) : assert(fps > 0 && fps <= 240, 'fps must be between 1 and 240');

  /// Size of the video in logical pixels.
  final Size size;

  /// Length of the video.
  final Duration duration;

  /// Frames per second.
  final int fps;

  /// Builds the picture of each frame.
  final VideoFrameBuilder builder;

  /// Fills the frame behind [builder]. Video has no transparency, so a
  /// translucent color is drawn over black.
  final Color background;

  /// Direction of text and layout. Use [TextDirection.rtl] for Arabic,
  /// Hebrew, Persian and Urdu videos.
  final TextDirection textDirection;

  /// Locale given to widgets through [Localizations], when it is set.
  final Locale? locale;

  /// Sound of the video, mixed from these clips.
  final List<AudioClip> audio;

  /// Fonts loaded at run time before the composition is shown or rendered,
  /// such as a brand font from a URL or a file the user picked. Fonts
  /// declared in `pubspec.yaml` do not need to be listed. See [VideoFont].
  final List<VideoFont> fonts;

  /// Number of frames in the video, at least 1.
  int get frameCount {
    final int count = (duration.inMicroseconds * fps / 1000000).round();
    return count < 1 ? 1 : count;
  }

  /// The [VideoFrame] at [index].
  VideoFrame frameAt(int index) =>
      VideoFrame(frame: index, fps: fps, frameCount: frameCount);

  /// A copy of this composition with some fields replaced.
  VideoComposition copyWith({
    Size? size,
    Duration? duration,
    int? fps,
    VideoFrameBuilder? builder,
    Color? background,
    TextDirection? textDirection,
    Locale? locale,
    List<AudioClip>? audio,
    List<VideoFont>? fonts,
  }) =>
      VideoComposition(
        size: size ?? this.size,
        duration: duration ?? this.duration,
        fps: fps ?? this.fps,
        builder: builder ?? this.builder,
        background: background ?? this.background,
        textDirection: textDirection ?? this.textDirection,
        locale: locale ?? this.locale,
        audio: audio ?? this.audio,
        fonts: fonts ?? this.fonts,
      );
}

/// Builds [composition] at the frame that [frame] holds.
///
/// It gives the composition everything a widget tree normally inherits from
/// the app: a [MediaQuery] of the video's size, the text direction, a
/// default text style and muted tickers. The player and the renderer both
/// use it, so what you preview is what you render.
class CompositionView extends StatelessWidget {
  /// Shows [composition] at [frame].
  const CompositionView({
    super.key,
    required this.composition,
    required this.frame,
    this.holds,
  });

  /// The composition to build.
  final VideoComposition composition;

  /// The frame to build. The view rebuilds when it changes.
  final ValueListenable<int> frame;

  /// Where [RenderHold.of] records pending work. When null, holds are
  /// ignored, which is what a live preview wants.
  final RenderHoldRegistry? holds;

  @override
  Widget build(BuildContext context) {
    final VideoComposition c = composition;
    Widget content = ValueListenableBuilder<int>(
      valueListenable: frame,
      builder: (BuildContext context, int index, Widget? _) {
        final VideoFrame f = c.frameAt(index.clamp(0, c.frameCount - 1));
        return VideoFrameScope(
          frame: f,
          child: Builder(
            builder: (BuildContext context) => c.builder(context, f),
          ),
        );
      },
    );
    if (c.locale != null) {
      // Localizations wraps its child in a Directionality taken from
      // WidgetsLocalizations, which is always left-to-right for the default
      // delegate. Restate the composition's direction under it.
      content = Localizations(
        locale: c.locale!,
        delegates: const <LocalizationsDelegate<Object?>>[
          DefaultWidgetsLocalizations.delegate,
        ],
        child: Directionality(
          textDirection: c.textDirection,
          child: content,
        ),
      );
    }
    return MediaQuery(
      data: MediaQueryData(size: c.size),
      child: Directionality(
        textDirection: c.textDirection,
        child: DefaultTextStyle(
          style: const TextStyle(
            color: Color(0xFFFFFFFF),
            fontSize: 32,
            decoration: TextDecoration.none,
          ),
          child: TickerMode(
            enabled: false,
            child: RenderHoldScope(
              registry: holds,
              child: ClipRect(
                child: SizedBox.fromSize(
                  size: c.size,
                  child: ColoredBox(
                    color: c.background.a < 1
                        ? Color.alphaBlend(
                            c.background, const Color(0xFF000000))
                        : c.background,
                    child: content,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
