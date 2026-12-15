import 'package:flutter/widgets.dart';

import 'video_frame.dart';

/// Shows [child] for part of the video, with its own local time.
///
/// Inside the sequence, [VideoFrame.of] counts from 0 at [from], and the
/// sequence's [duration] is the frame's `duration`. Outside that window the
/// child is not built at all, so a scene costs nothing before it starts.
///
/// Sequences are usually stacked:
///
/// ```dart
/// Stack(
///   children: [
///     const Background(),
///     Sequence(
///       from: Duration.zero,
///       duration: const Duration(seconds: 2),
///       child: const Title(),
///     ),
///     Sequence(
///       from: const Duration(seconds: 2),
///       child: const Details(),
///     ),
///   ],
/// )
/// ```
class Sequence extends StatelessWidget {
  /// Shows [child] from [from] for [duration], or to the end of the parent
  /// scope when [duration] is null.
  const Sequence({
    super.key,
    this.from = Duration.zero,
    this.duration,
    required this.child,
  });

  /// When the sequence starts, in the time of the parent scope.
  final Duration from;

  /// How long the sequence lasts. Null lasts to the end of the parent scope.
  final Duration? duration;

  /// What the sequence shows.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final VideoFrame parent = VideoFrame.of(context);
    final int start = parent.frameAt(from);
    final int count = duration == null
        ? parent.frameCount - start
        : parent.frameAt(duration!);
    final int local = parent.frame - start;
    if (count < 1 || local < 0 || local >= count) {
      return const SizedBox.shrink();
    }
    return VideoFrameScope(
      frame: VideoFrame(
        frame: local,
        fps: parent.fps,
        frameCount: count,
        absoluteFrame: parent.absoluteFrame ?? parent.frame,
      ),
      child: child,
    );
  }
}

/// Repeats [child] every [period].
///
/// The child sees a local time that starts again at 0 each period. Set
/// [times] to stop repeating after that many periods.
class Loop extends StatelessWidget {
  /// Repeats [child] every [period].
  const Loop({
    super.key,
    required this.period,
    this.times,
    required this.child,
  }) : assert(times == null || times > 0, 'times must be positive');

  /// Length of one repetition.
  final Duration period;

  /// How many repetitions to show. Null repeats to the end of the scope.
  final int? times;

  /// What repeats.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final VideoFrame parent = VideoFrame.of(context);
    final int length = parent.frameAt(period);
    if (length < 1) return const SizedBox.shrink();
    if (times != null && parent.frame >= length * times!) {
      return const SizedBox.shrink();
    }
    return VideoFrameScope(
      frame: VideoFrame(
        frame: parent.frame % length,
        fps: parent.fps,
        frameCount: length,
        absoluteFrame: parent.absoluteFrame ?? parent.frame,
      ),
      child: child,
    );
  }
}

/// Stops the time of [child] at [at].
///
/// Useful to hold the last frame of a scene, or to show a still of an
/// animated widget.
class Freeze extends StatelessWidget {
  /// Shows [child] as it is at [at].
  const Freeze({super.key, required this.at, required this.child});

  /// The moment the child stays at, in the time of the parent scope.
  final Duration at;

  /// What is frozen.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final VideoFrame parent = VideoFrame.of(context);
    return VideoFrameScope(
      frame: VideoFrame(
        frame: parent.frameAt(at).clamp(0, parent.frameCount - 1),
        fps: parent.fps,
        frameCount: parent.frameCount,
        absoluteFrame: parent.absoluteFrame ?? parent.frame,
      ),
      child: child,
    );
  }
}

/// One scene of a [Series].
@immutable
class SeriesEntry {
  /// A scene that lasts [duration].
  const SeriesEntry({required this.duration, required this.child});

  /// How long the scene lasts, including the transitions at its edges.
  final Duration duration;

  /// What the scene shows. It sees a local time that starts at 0.
  final Widget child;
}

/// Plays scenes one after the other.
///
/// Each scene has its own local time, as in a [Sequence]. A [transition]
/// overlaps neighbouring scenes: the next scene starts while the current
/// one ends, so the series is shorter than the sum of its scenes by one
/// transition per cut.
///
/// ```dart
/// Series(
///   transition: SeriesTransition.fade(),
///   children: [
///     SeriesEntry(duration: const Duration(seconds: 3), child: const Intro()),
///     SeriesEntry(duration: const Duration(seconds: 5), child: const Stats()),
///     SeriesEntry(duration: const Duration(seconds: 2), child: const Outro()),
///   ],
/// )
/// ```
class Series extends StatelessWidget {
  /// Plays [children] in order.
  const Series({
    super.key,
    required this.children,
    this.transition = SeriesTransition.none,
  });

  /// The scenes, in order.
  final List<SeriesEntry> children;

  /// How one scene gives way to the next.
  final SeriesTransition transition;

  /// Length of a series of [entries] joined by [transition].
  static Duration lengthOf(
    List<SeriesEntry> entries, {
    SeriesTransition transition = SeriesTransition.none,
  }) {
    if (entries.isEmpty) return Duration.zero;
    Duration total = Duration.zero;
    for (final SeriesEntry e in entries) {
      total += e.duration;
    }
    return total - transition.duration * (entries.length - 1);
  }

  @override
  Widget build(BuildContext context) {
    final VideoFrame parent = VideoFrame.of(context);
    final int overlap = parent.frameAt(transition.duration);
    final List<Widget> visible = <Widget>[];
    int start = 0;
    for (int i = 0; i < children.length; i++) {
      final SeriesEntry entry = children[i];
      final int count = parent.frameAt(entry.duration);
      final int local = parent.frame - start;
      if (count > 0 && local >= 0 && local < count) {
        Widget scene = VideoFrameScope(
          frame: VideoFrame(
            frame: local,
            fps: parent.fps,
            frameCount: count,
            absoluteFrame: parent.absoluteFrame ?? parent.frame,
          ),
          child: entry.child,
        );
        if (overlap > 0) {
          if (i > 0 && local < overlap) {
            scene = transition.build(
              scene,
              transition.curve.transform((local + 1) / (overlap + 1)),
              incoming: true,
            );
          } else if (i < children.length - 1 && local >= count - overlap) {
            final int into = local - (count - overlap);
            scene = transition.build(
              scene,
              transition.curve.transform((into + 1) / (overlap + 1)),
              incoming: false,
            );
          }
        }
        visible.add(KeyedSubtree(key: ValueKey<int>(i), child: scene));
      }
      start += count - overlap;
    }
    return Stack(fit: StackFit.expand, children: visible);
  }
}

/// How a [Series] moves from one scene to the next.
abstract class SeriesTransition {
  /// A transition that lasts [duration].
  const SeriesTransition({required this.duration, this.curve = Curves.linear});

  /// The next scene fades in over the current one.
  const factory SeriesTransition.fade({Duration duration, Curve curve}) =
      _FadeTransition;

  /// The next scene pushes the current one out, moving towards
  /// [direction].
  const factory SeriesTransition.slide({
    Duration duration,
    Curve curve,
    AxisDirection direction,
  }) = _SlideTransition;

  /// The current scene shrinks and fades as the next one grows in.
  const factory SeriesTransition.zoom({Duration duration, Curve curve}) =
      _ZoomTransition;

  /// A cut: scenes do not overlap.
  static const SeriesTransition none = _NoTransition();

  /// How long neighbouring scenes overlap.
  final Duration duration;

  /// Shapes the progress given to [build].
  final Curve curve;

  /// Wraps a scene during the transition.
  ///
  /// [t] goes from 0.0 to 1.0 over the transition, for both scenes.
  /// [incoming] is true for the scene that is arriving.
  Widget build(Widget scene, double t, {required bool incoming});
}

class _NoTransition extends SeriesTransition {
  const _NoTransition() : super(duration: Duration.zero);

  @override
  Widget build(Widget scene, double t, {required bool incoming}) => scene;
}

class _FadeTransition extends SeriesTransition {
  const _FadeTransition({
    super.duration = const Duration(milliseconds: 500),
    super.curve = Curves.easeInOut,
  });

  @override
  Widget build(Widget scene, double t, {required bool incoming}) =>
      incoming ? Opacity(opacity: t, child: scene) : scene;
}

class _SlideTransition extends SeriesTransition {
  const _SlideTransition({
    super.duration = const Duration(milliseconds: 600),
    super.curve = Curves.easeInOutCubic,
    this.direction = AxisDirection.left,
  });

  final AxisDirection direction;

  @override
  Widget build(Widget scene, double t, {required bool incoming}) {
    final Offset unit = switch (direction) {
      AxisDirection.left => const Offset(-1, 0),
      AxisDirection.right => const Offset(1, 0),
      AxisDirection.up => const Offset(0, -1),
      AxisDirection.down => const Offset(0, 1),
    };
    final Offset shift = incoming ? -unit * (1 - t) : unit * t;
    return FractionalTranslation(translation: shift, child: scene);
  }
}

class _ZoomTransition extends SeriesTransition {
  const _ZoomTransition({
    super.duration = const Duration(milliseconds: 500),
    super.curve = Curves.easeInOut,
  });

  @override
  Widget build(Widget scene, double t, {required bool incoming}) {
    if (incoming) {
      return Opacity(
        opacity: t,
        child: Transform.scale(scale: 1.15 - 0.15 * t, child: scene),
      );
    }
    return Opacity(
      opacity: 1 - t,
      child: Transform.scale(scale: 1 - 0.1 * t, child: scene),
    );
  }
}
