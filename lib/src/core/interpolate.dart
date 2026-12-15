import 'package:flutter/animation.dart';

/// What [interpolate] returns for an input outside its input range.
enum Extrapolation {
  /// Hold the output at the nearest end of the output range.
  clamp,

  /// Continue the line of the nearest segment.
  extend,

  /// Return the input unchanged.
  identity,
}

/// Maps [input] from [inputRange] to [outputRange].
///
/// The ranges have the same length, at least 2, and [inputRange] increases.
/// Each pair of neighbours forms a segment, and [curve] shapes the motion
/// inside every segment:
///
/// ```dart
/// // Fade in over the first 10 frames, stay, fade out over the last 10.
/// final opacity = interpolate(
///   frame.frame.toDouble(),
///   [0, 10, 80, 90],
///   [0, 1, 1, 0],
/// );
/// ```
double interpolate(
  double input,
  List<double> inputRange,
  List<double> outputRange, {
  Curve curve = Curves.linear,
  Extrapolation left = Extrapolation.clamp,
  Extrapolation right = Extrapolation.clamp,
}) {
  _checkRanges(inputRange, outputRange.length);
  if (input < inputRange.first) {
    return _outside(input, inputRange, outputRange, 0, left);
  }
  if (input > inputRange.last) {
    return _outside(
        input, inputRange, outputRange, inputRange.length - 2, right);
  }
  final int i = _segment(input, inputRange);
  final double a = inputRange[i];
  final double b = inputRange[i + 1];
  final double t = b == a ? 1.0 : (input - a) / (b - a);
  return outputRange[i] +
      (outputRange[i + 1] - outputRange[i]) * curve.transform(t.clamp(0, 1));
}

/// Maps [input] from [inputRange] to a color between [colors].
///
/// Works like [interpolate] and always clamps outside the input range.
Color interpolateColor(
  double input,
  List<double> inputRange,
  List<Color> colors, {
  Curve curve = Curves.linear,
}) {
  _checkRanges(inputRange, colors.length);
  if (input <= inputRange.first) return colors.first;
  if (input >= inputRange.last) return colors.last;
  final int i = _segment(input, inputRange);
  final double a = inputRange[i];
  final double b = inputRange[i + 1];
  final double t = b == a ? 1.0 : (input - a) / (b - a);
  return Color.lerp(colors[i], colors[i + 1], curve.transform(t.clamp(0, 1)))!;
}

/// Maps [input] from [inputRange] to a point between [points].
///
/// Works like [interpolate] and always clamps outside the input range.
Offset interpolateOffset(
  double input,
  List<double> inputRange,
  List<Offset> points, {
  Curve curve = Curves.linear,
}) =>
    Offset(
      interpolate(
        input,
        inputRange,
        <double>[for (final Offset p in points) p.dx],
        curve: curve,
      ),
      interpolate(
        input,
        inputRange,
        <double>[for (final Offset p in points) p.dy],
        curve: curve,
      ),
    );

void _checkRanges(List<double> inputRange, int outputLength) {
  if (inputRange.length < 2) {
    throw ArgumentError.value(
      inputRange,
      'inputRange',
      'needs at least two values',
    );
  }
  if (inputRange.length != outputLength) {
    throw ArgumentError(
      'inputRange has ${inputRange.length} values and the output range has '
      '$outputLength; they must have the same length.',
    );
  }
  for (int i = 1; i < inputRange.length; i++) {
    if (inputRange[i] < inputRange[i - 1]) {
      throw ArgumentError.value(
        inputRange,
        'inputRange',
        'must not decrease (index $i)',
      );
    }
  }
}

int _segment(double input, List<double> inputRange) {
  for (int i = 1; i < inputRange.length - 1; i++) {
    if (input < inputRange[i]) return i - 1;
  }
  return inputRange.length - 2;
}

double _outside(
  double input,
  List<double> inputRange,
  List<double> outputRange,
  int segment,
  Extrapolation mode,
) {
  switch (mode) {
    case Extrapolation.identity:
      return input;
    case Extrapolation.clamp:
      return input < inputRange.first ? outputRange.first : outputRange.last;
    case Extrapolation.extend:
      final double a = inputRange[segment];
      final double b = inputRange[segment + 1];
      if (b == a) return outputRange[segment + 1];
      final double slope =
          (outputRange[segment + 1] - outputRange[segment]) / (b - a);
      return outputRange[segment] + (input - a) * slope;
  }
}
