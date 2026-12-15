/// Base class of every error that frameforge throws on purpose.
///
/// Catch it to handle all of them, or catch one of the subclasses:
///
/// ```dart
/// try {
///   await VideoRenderer.render(composition, output: output);
/// } on RenderCancelledException {
///   // The user pressed cancel.
/// } on FrameforgeException catch (e) {
///   showError(e.message);
/// }
/// ```
sealed class FrameforgeException implements Exception {
  const FrameforgeException(this.message);

  /// What went wrong, in a sentence that can be shown to a developer.
  final String message;

  @override
  String toString() => '$runtimeType: $message';
}

/// The platform, browser or device cannot encode video.
///
/// On the web this means the browser has no WebCodecs, or no H.264
/// encoder. On iOS, macOS and Linux, frameforge has no encoder yet.
class UnsupportedPlatformException extends FrameforgeException {
  /// Creates the exception.
  const UnsupportedPlatformException(super.message);
}

/// The composition or the render settings cannot produce a video.
class InvalidCompositionException extends FrameforgeException {
  /// Creates the exception.
  const InvalidCompositionException(super.message);
}

/// The video encoder of the platform failed.
class EncoderException extends FrameforgeException {
  /// Creates the exception.
  const EncoderException(super.message, {this.code = 'encoder_error'});

  /// A short machine-readable reason, such as `encoder_error`,
  /// `unsupported_size` or `io_error`.
  final String code;
}

/// A sound of the composition could not be read or decoded.
class AudioDecodeException extends FrameforgeException {
  /// Creates the exception.
  const AudioDecodeException(super.message, {required this.source});

  /// Describes the sound that failed, such as `asset "assets/music.mp3"`.
  final String source;
}

/// A `RenderHold` stayed pending for longer than the render allows.
class RenderHoldTimeoutException extends FrameforgeException {
  /// Creates the exception.
  const RenderHoldTimeoutException(
    super.message, {
    required this.frame,
    required this.labels,
  });

  /// The frame that could not be captured.
  final int frame;

  /// Labels of the holds that were still pending.
  final List<String> labels;
}

/// A font of the composition could not be read or loaded.
class FontLoadException extends FrameforgeException {
  /// Creates the exception.
  const FontLoadException(
    super.message, {
    required this.family,
    required this.source,
  });

  /// The family that failed, as given to `VideoFont`.
  final String family;

  /// Describes the font file that failed, such as `file "C:/fonts/brand.ttf"`.
  final String source;
}

/// The render was cancelled with `RenderJob.cancel`.
class RenderCancelledException extends FrameforgeException {
  /// Creates the exception.
  const RenderCancelledException() : super('The render was cancelled.');
}
