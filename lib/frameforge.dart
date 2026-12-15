/// Render Flutter widgets into MP4 videos, on the device.
///
/// Describe a video as a `VideoComposition`: a size, a frame rate, a
/// duration and a builder that draws each frame with widgets. Preview it
/// with `VideoCompositionPlayer` and render it with `VideoRenderer`.
///
/// ```dart
/// final composition = VideoComposition(
///   size: const Size(1080, 1080),
///   duration: const Duration(seconds: 3),
///   builder: (context, frame) => Center(
///     child: Transform.scale(
///       scale: frame.spring(),
///       child: const FlutterLogo(size: 400),
///     ),
///   ),
/// );
///
/// final result = await VideoRenderer.render(
///   composition,
///   output: RenderOutput.file('${dir.path}/logo.mp4'),
/// );
/// ```
library;

export 'src/audio/audio_clip.dart';
export 'src/audio/pcm.dart' show PcmAudio;
export 'src/audio/wav.dart' show decodeWav, encodeWav;
export 'src/core/composition.dart';
export 'src/core/interpolate.dart';
export 'src/core/render_hold.dart' show RenderHold;
export 'src/core/timeline.dart';
export 'src/core/video_frame.dart';
export 'src/errors.dart';
export 'src/fonts/video_font.dart' hide checkFontBytes;
export 'src/mp4/mp4_info.dart';
export 'src/player/player.dart';
export 'src/render/render_types.dart';
export 'src/render/renderer.dart';
