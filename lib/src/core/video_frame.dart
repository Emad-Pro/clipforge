/// @docImport 'composition.dart';
/// @docImport 'timeline.dart';
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// The moment of a composition that is being built.
///
/// Every widget inside a [VideoComposition] reads the current frame with
/// [VideoFrame.of] and derives all of its animation from it. The same frame
/// always builds the same picture, which is what makes rendering exact: a
/// video rendered twice is identical, whatever the speed of the device.
///
/// Inside a [Sequence] the frame is local: frame 0 is the first frame of the
/// sequence, not of the whole video.
@immutable
class VideoFrame {
  /// Creates a frame. Compositions create frames for you; you need this
  /// constructor only to test a widget outside a composition.
  const VideoFrame({
    required this.frame,
    required this.fps,
    required this.frameCount,
    this.absoluteFrame,
  })  : assert(fps > 0, 'fps must be positive'),
        assert(frameCount > 0, 'frameCount must be positive');

  /// The index of this frame, counted from 0.
  final int frame;

  /// Frames per second of the composition.
  final int fps;

  /// Number of frames in this scope: the whole video, or the current
  /// [Sequence].
  final int frameCount;

  /// The index of this frame in the whole video, ignoring any [Sequence].
  ///
  /// Equal to [frame] at the top level of a composition.
  final int? absoluteFrame;

  /// The frame of the composition that is currently being built.
  ///
  /// Throws a [FlutterError] when [context] is not inside a
  /// [VideoComposition]; use [maybeOf] to test for that.
  static VideoFrame of(BuildContext context) {
    final VideoFrame? frame = maybeOf(context);
    if (frame == null) {
      throw FlutterError.fromParts(<DiagnosticsNode>[
        ErrorSummary('VideoFrame.of() was called outside a VideoComposition.'),
        ErrorDescription(
          'VideoFrame.of() reads the frame that a VideoComposition is '
          'building. The widget that called it is not below one.',
        ),
        ErrorHint(
          'Build the widget from VideoComposition.builder, or show the '
          'composition with VideoCompositionPlayer.',
        ),
        context.describeElement('The context used was'),
      ]);
    }
    return frame;
  }

  /// The current frame, or null when [context] is not inside a
  /// [VideoComposition].
  static VideoFrame? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<VideoFrameScope>()?.frame;

  /// The time of this frame, from the start of its scope.
  Duration get time => Duration(microseconds: (frame * 1000000 / fps).round());

  /// The time of this frame in seconds, from the start of its scope.
  double get seconds => frame / fps;

  /// The length of this scope.
  Duration get duration =>
      Duration(microseconds: (frameCount * 1000000 / fps).round());

  /// How far this frame is through its scope, from 0.0 on the first frame to
  /// 1.0 on the last one.
  double get progress => frameCount <= 1 ? 1.0 : frame / (frameCount - 1);

  /// Whether this is the first frame of its scope.
  bool get isFirst => frame == 0;

  /// Whether this is the last frame of its scope.
  bool get isLast => frame == frameCount - 1;

  /// Converts [time] to a frame index at this frame rate, rounding to the
  /// nearest frame.
  int frameAt(Duration time) => (time.inMicroseconds * fps / 1000000).round();

  /// How far this frame is between [begin] and [end], from 0.0 to 1.0, with
  /// [curve] applied.
  ///
  /// Before [begin] it returns 0.0 and after [end] it returns 1.0, so a
  /// sequence of `interval` calls describes a whole animation:
  ///
  /// ```dart
  /// final f = VideoFrame.of(context);
  /// final fadeIn = f.interval(Duration.zero, const Duration(milliseconds: 400),
  ///     curve: Curves.easeOut);
  /// final fadeOut = f.interval(
  ///   const Duration(seconds: 2),
  ///   const Duration(milliseconds: 2400),
  /// );
  /// final opacity = fadeIn * (1 - fadeOut);
  /// ```
  double interval(Duration begin, Duration end, {Curve curve = Curves.linear}) {
    assert(end >= begin, 'end must not be before begin');
    final double from = begin.inMicroseconds / 1000000;
    final double to = end.inMicroseconds / 1000000;
    if (to <= from) return seconds >= to ? 1.0 : 0.0;
    final double t = ((seconds - from) / (to - from)).clamp(0.0, 1.0);
    return curve.transform(t);
  }

  /// Position of a spring released at [delay], from [from] towards [to].
  ///
  /// See [spring] for the parameters.
  double spring({
    Duration delay = Duration.zero,
    double from = 0,
    double to = 1,
    double mass = 1,
    double stiffness = 100,
    double damping = 10,
  }) {
    final double t = math.max(0, seconds - delay.inMicroseconds / 1000000);
    return springValue(
      t,
      from: from,
      to: to,
      mass: mass,
      stiffness: stiffness,
      damping: damping,
    );
  }

  /// A copy of this frame moved to another index or scope.
  VideoFrame copyWith({int? frame, int? frameCount}) => VideoFrame(
        frame: frame ?? this.frame,
        fps: fps,
        frameCount: frameCount ?? this.frameCount,
        absoluteFrame: absoluteFrame ?? this.frame,
      );

  @override
  bool operator ==(Object other) =>
      other is VideoFrame &&
      other.frame == frame &&
      other.fps == fps &&
      other.frameCount == frameCount &&
      other.absoluteFrame == absoluteFrame;

  @override
  int get hashCode => Object.hash(frame, fps, frameCount, absoluteFrame);

  @override
  String toString() => 'VideoFrame($frame/$frameCount @ ${fps}fps)';
}

/// Position of a damped spring [seconds] after its release, moving from
/// [from] to [to].
///
/// The defaults give a lively spring that overshoots a little and settles in
/// about one second. Raise [damping] to remove the bounce, raise [stiffness]
/// to make it faster, raise [mass] to make it heavier and slower.
double springValue(
  double seconds, {
  double from = 0,
  double to = 1,
  double mass = 1,
  double stiffness = 100,
  double damping = 10,
}) {
  assert(mass > 0 && stiffness > 0 && damping >= 0, 'invalid spring');
  if (seconds <= 0) return from;
  final double w0 = math.sqrt(stiffness / mass);
  final double zeta = damping / (2 * math.sqrt(stiffness * mass));
  final double x0 = from - to; // displacement at release, velocity 0
  double x;
  if (zeta < 1) {
    final double wd = w0 * math.sqrt(1 - zeta * zeta);
    x = math.exp(-zeta * w0 * seconds) *
        (x0 * math.cos(wd * seconds) +
            (zeta * w0 * x0 / wd) * math.sin(wd * seconds));
  } else if (zeta == 1) {
    x = math.exp(-w0 * seconds) * (x0 + w0 * x0 * seconds);
  } else {
    final double s = math.sqrt(zeta * zeta - 1);
    final double r1 = -w0 * (zeta - s);
    final double r2 = -w0 * (zeta + s);
    final double c2 = (r1 * x0) / (r1 - r2);
    final double c1 = x0 - c2;
    x = c1 * math.exp(r1 * seconds) + c2 * math.exp(r2 * seconds);
  }
  return to + x;
}

/// Makes a [VideoFrame] available to [VideoFrame.of] below it.
///
/// Compositions, [Sequence] and the other timeline widgets insert it for you.
class VideoFrameScope extends InheritedWidget {
  /// Provides [frame] to [child].
  const VideoFrameScope({super.key, required this.frame, required super.child});

  /// The frame that widgets below read.
  final VideoFrame frame;

  @override
  bool updateShouldNotify(VideoFrameScope oldWidget) =>
      frame != oldWidget.frame;
}
