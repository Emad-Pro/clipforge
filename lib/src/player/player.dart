import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../core/composition.dart';
import '../fonts/video_font.dart';

/// Plays, pauses and seeks a [VideoCompositionPlayer].
///
/// The controller's value is the frame on screen, so a widget can follow
/// it with a [ValueListenableBuilder].
class VideoCompositionController extends ValueNotifier<int> {
  /// Starts at [initialFrame], playing when [autoplay] is true.
  VideoCompositionController({
    int initialFrame = 0,
    bool autoplay = true,
    this.loop = true,
  })  : _playing = autoplay,
        super(initialFrame);

  /// Whether playback starts again at the end.
  bool loop;

  bool _playing;
  int _frameCount = 1;
  int _fps = 30;

  /// Whether the composition is playing.
  bool get isPlaying => _playing;

  /// Frames in the attached composition.
  int get frameCount => _frameCount;

  /// The time of the frame on screen.
  Duration get position =>
      Duration(microseconds: (value * 1000000 / _fps).round());

  /// Starts playing. At the last frame, it starts again from the first.
  void play() {
    if (_playing) return;
    if (value >= _frameCount - 1) value = 0;
    _playing = true;
    notifyListeners();
  }

  /// Stops on the current frame.
  void pause() {
    if (!_playing) return;
    _playing = false;
    notifyListeners();
  }

  /// Plays when paused and pauses when playing.
  void toggle() => _playing ? pause() : play();

  /// Shows [frame], clamped to the composition.
  void seekToFrame(int frame) {
    value = frame.clamp(0, _frameCount - 1);
  }

  /// Shows the frame at [time].
  void seekTo(Duration time) =>
      seekToFrame((time.inMicroseconds * _fps / 1000000).round());

  void _attach(VideoComposition composition) {
    _frameCount = composition.frameCount;
    _fps = composition.fps;
    if (value >= _frameCount) value = _frameCount - 1;
  }
}

/// Shows a [VideoComposition] in the app, playing in real time.
///
/// It builds the composition exactly as the renderer does, so the preview
/// matches the video frame for frame. Sound is not played.
///
/// ```dart
/// VideoCompositionPlayer(composition: intro)
/// ```
class VideoCompositionPlayer extends StatefulWidget {
  /// Shows [composition].
  const VideoCompositionPlayer({
    super.key,
    required this.composition,
    this.controller,
    this.autoplay = true,
    this.loop = true,
    this.showControls = true,
    this.fit = BoxFit.contain,
  });

  /// What to play.
  final VideoComposition composition;

  /// Controls playback from outside. Without one, the player makes its own.
  final VideoCompositionController? controller;

  /// Whether a player without a [controller] starts playing.
  final bool autoplay;

  /// Whether a player without a [controller] loops.
  final bool loop;

  /// Whether to show the play button, the timeline and the time.
  final bool showControls;

  /// How the composition fits the space of the player.
  final BoxFit fit;

  @override
  State<VideoCompositionPlayer> createState() => _VideoCompositionPlayerState();
}

class _VideoCompositionPlayerState extends State<VideoCompositionPlayer>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  VideoCompositionController? _own;
  Duration? _anchorElapsed;
  int _anchorFrame = 0;
  int _lastFrame = -1;
  bool _wasPlaying = false;
  bool _fontsReady = true;

  VideoCompositionController get _controller =>
      widget.controller ??
      (_own ??= VideoCompositionController(
        autoplay: widget.autoplay,
        loop: widget.loop,
      ));

  @override
  void initState() {
    super.initState();
    _controller
      .._attach(widget.composition)
      ..addListener(_sync);
    _sync();
    _loadFonts();
  }

  @override
  void didUpdateWidget(VideoCompositionPlayer old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      (old.controller ?? _own)?.removeListener(_sync);
      if (widget.controller != null) {
        _own?.dispose();
        _own = null;
      }
      _controller.addListener(_sync);
    }
    _controller._attach(widget.composition);
    _anchorElapsed = null;
    _sync();
    if (!listEquals(old.composition.fonts, widget.composition.fonts)) {
      _loadFonts();
    }
  }

  /// Shows the background until the composition's fonts are loaded, so the
  /// preview never flashes a fallback font. A font that fails is reported
  /// and the preview goes on with the fallback.
  void _loadFonts() {
    final VideoComposition target = widget.composition;
    if (VideoFont.allLoaded(target.fonts)) {
      _fontsReady = true;
      return;
    }
    _fontsReady = false;
    void done() {
      if (mounted && identical(widget.composition, target)) {
        setState(() => _fontsReady = true);
      }
    }

    VideoFont.loadAll(target.fonts).then((_) => done(),
        onError: (Object error, StackTrace stack) {
      FlutterError.reportError(FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'clipforge',
        context: ErrorDescription('while loading the fonts of a composition'),
      ));
      done();
    });
  }

  void _sync() {
    final bool playing = _controller.isPlaying;
    if (playing != _wasPlaying) {
      _wasPlaying = playing;
      _anchorElapsed = null;
      if (playing && !_ticker.isActive) {
        _ticker.start();
      } else if (!playing && _ticker.isActive) {
        _ticker.stop();
      }
    }
  }

  void _tick(Duration elapsed) {
    final VideoCompositionController c = _controller;
    // A seek moves the frame from outside: restart the clock from there.
    if (_anchorElapsed == null || c.value != _lastFrame) {
      _anchorElapsed = elapsed;
      _anchorFrame = c.value;
      _lastFrame = c.value;
      return;
    }
    final int fps = widget.composition.fps;
    final int count = widget.composition.frameCount;
    int next = _anchorFrame +
        ((elapsed - _anchorElapsed!).inMicroseconds * fps / 1000000).floor();
    if (next >= count) {
      if (!c.loop) {
        c.value = count - 1;
        _lastFrame = c.value;
        c.pause();
        return;
      }
      next = 0;
      _anchorElapsed = elapsed;
      _anchorFrame = 0;
    }
    _lastFrame = next;
    c.value = next;
  }

  @override
  void dispose() {
    _controller.removeListener(_sync);
    _ticker.dispose();
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final VideoComposition c = widget.composition;
    final Widget video = GestureDetector(
      onTap: _controller.toggle,
      child: ClipRect(
        child: FittedBox(
          fit: widget.fit,
          child: SizedBox.fromSize(
            size: c.size,
            child: _fontsReady
                ? CompositionView(composition: c, frame: _controller)
                : ColoredBox(
                    color: Color.alphaBlend(
                      c.background,
                      const Color(0xFF000000),
                    ),
                  ),
          ),
        ),
      ),
    );
    if (!widget.showControls) return video;
    return Stack(
      children: <Widget>[
        Positioned.fill(child: video),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: _Controls(controller: _controller, composition: c),
        ),
      ],
    );
  }
}

const Color _white = Color(0xFFFFFFFF);
const Color _white24 = Color(0x3DFFFFFF);

/// Play/pause, a scrubber and the time, drawn with plain widgets so the
/// player has no dependency on a design system.
class _Controls extends StatelessWidget {
  const _Controls({required this.controller, required this.composition});

  final VideoCompositionController controller;
  final VideoComposition composition;

  static String _time(Duration d) {
    final int s = d.inSeconds;
    final int cs = (d.inMilliseconds % 1000) ~/ 10;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}.'
        '${cs.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Color(0x00000000), Color(0xB3000000)],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 16, 12, 4),
        child: ValueListenableBuilder<int>(
          valueListenable: controller,
          builder: (BuildContext context, int frame, Widget? _) {
            final int last = composition.frameCount - 1;
            return Row(
              children: <Widget>[
                _PlayButton(
                  playing: controller.isPlaying,
                  onPressed: controller.toggle,
                ),
                Expanded(
                  child: _Scrubber(
                    value: last < 1 ? 0 : frame.clamp(0, last) / last,
                    onChanged: (double v) =>
                        controller.seekToFrame((v * last).round()),
                  ),
                ),
                Text(
                  '${_time(controller.position)} / '
                  '${_time(composition.duration)}',
                  style: const TextStyle(
                    color: _white,
                    fontSize: 12,
                    fontFeatures: <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({required this.playing, required this.onPressed});

  final bool playing;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: playing ? 'Pause' : 'Play',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: CustomPaint(
              size: const Size.square(18),
              painter: _PlayPausePainter(playing: playing),
            ),
          ),
        ),
      ),
    );
  }
}

class _PlayPausePainter extends CustomPainter {
  const _PlayPausePainter({required this.playing});

  final bool playing;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()..color = _white;
    final double w = size.width;
    final double h = size.height;
    if (playing) {
      final double bar = w * 0.3;
      final Radius r = Radius.circular(bar * 0.2);
      canvas
        ..drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.1, 0, bar, h), r),
          paint,
        )
        ..drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.6, 0, bar, h), r),
          paint,
        );
    } else {
      canvas.drawPath(
        Path()
          ..moveTo(w * 0.15, 0)
          ..lineTo(w, h / 2)
          ..lineTo(w * 0.15, h)
          ..close(),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_PlayPausePainter old) => old.playing != playing;
}

/// A thin track with a thumb; tap or drag anywhere on it to seek.
class _Scrubber extends StatelessWidget {
  const _Scrubber({required this.value, required this.onChanged});

  /// Position from 0 to 1.
  final double value;
  final ValueChanged<double> onChanged;

  static const double _inset = 10;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = constraints.maxWidth - _inset * 2;
        void seek(Offset local) {
          if (width <= 0) return;
          onChanged(((local.dx - _inset) / width).clamp(0.0, 1.0));
        }

        final int percent = (value * 100).round();
        return Semantics(
          slider: true,
          value: '$percent%',
          increasedValue: '${(percent + 5).clamp(0, 100)}%',
          decreasedValue: '${(percent - 5).clamp(0, 100)}%',
          onIncrease: () => onChanged((value + 0.05).clamp(0.0, 1.0)),
          onDecrease: () => onChanged((value - 0.05).clamp(0.0, 1.0)),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (TapDownDetails d) => seek(d.localPosition),
            onHorizontalDragStart: (DragStartDetails d) =>
                seek(d.localPosition),
            onHorizontalDragUpdate: (DragUpdateDetails d) =>
                seek(d.localPosition),
            child: SizedBox(
              height: 48,
              child: CustomPaint(
                painter: _ScrubberPainter(value: value, inset: _inset),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ScrubberPainter extends CustomPainter {
  const _ScrubberPainter({required this.value, required this.inset});

  final double value;
  final double inset;

  @override
  void paint(Canvas canvas, Size size) {
    final double y = size.height / 2;
    final double left = inset;
    final double right = size.width - inset;
    final double x = left + (right - left) * value.clamp(0.0, 1.0);
    final Paint track = Paint()
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawLine(Offset(left, y), Offset(right, y), track..color = _white24)
      ..drawLine(Offset(left, y), Offset(x, y), track..color = _white)
      ..drawCircle(Offset(x, y), 7, Paint()..color = _white);
  }

  @override
  bool shouldRepaint(_ScrubberPainter old) =>
      old.value != value || old.inset != inset;
}
