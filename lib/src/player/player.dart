import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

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
        library: 'frameforge',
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
    return Material(
      type: MaterialType.transparency,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[Color(0x00000000), Color(0xB3000000)],
          ),
        ),
        child: IconTheme(
          data: const IconThemeData(color: Colors.white),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 16, 12, 4),
            child: ValueListenableBuilder<int>(
              valueListenable: controller,
              builder: (BuildContext context, int frame, Widget? _) {
                final int last = composition.frameCount - 1;
                return Row(
                  children: <Widget>[
                    IconButton(
                      tooltip: controller.isPlaying ? 'Pause' : 'Play',
                      icon: Icon(
                        controller.isPlaying ? Icons.pause : Icons.play_arrow,
                      ),
                      onPressed: controller.toggle,
                    ),
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          activeTrackColor: Colors.white,
                          inactiveTrackColor: Colors.white24,
                          thumbColor: Colors.white,
                          overlayColor: Colors.white24,
                          trackHeight: 3,
                        ),
                        child: Slider(
                          value: frame.clamp(0, last).toDouble(),
                          max: last < 1 ? 1 : last.toDouble(),
                          onChanged: (double v) =>
                              controller.seekToFrame(v.round()),
                        ),
                      ),
                    ),
                    Text(
                      '${_time(controller.position)} / '
                      '${_time(composition.duration)}',
                      style: const TextStyle(
                        color: Colors.white,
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
        ),
      ),
    );
  }
}
