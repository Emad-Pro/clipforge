import 'package:flutter/widgets.dart';

/// Holds back the capture of a frame until some work is done.
///
/// The renderer waits for images by itself. Use a hold for any other work
/// a frame depends on, such as a font, a map tile or data from a file:
///
/// ```dart
/// class _ChartState extends State<Chart> {
///   List<double>? _points;
///
///   @override
///   void didChangeDependencies() {
///     super.didChangeDependencies();
///     if (_points != null) return;
///     final RenderHold hold = RenderHold.of(context, 'chart data');
///     loadPoints().then((List<double> points) {
///       if (mounted) setState(() => _points = points);
///     }).whenComplete(hold.release);
///   }
///   ...
/// }
/// ```
///
/// A hold that is never released fails the render after
/// `RenderSettings.holdTimeout`, with the hold's label in the error. In a
/// live preview holds do nothing.
class RenderHold {
  RenderHold._(this.label, this._registry);

  /// Says what the frame waits for. It appears in timeout errors.
  final String label;

  final RenderHoldRegistry? _registry;
  bool _released = false;

  /// Whether [release] was called.
  bool get isReleased => _released;

  /// Lets the renderer capture the frame. Calling it again does nothing.
  void release() {
    if (_released) return;
    _released = true;
    _registry?._release(this);
  }

  /// Starts a hold on the composition that [context] belongs to.
  static RenderHold of(BuildContext context, String label) {
    final RenderHoldRegistry? registry =
        context.getInheritedWidgetOfExactType<RenderHoldScope>()?.registry;
    final RenderHold hold = RenderHold._(label, registry);
    registry?._add(hold);
    return hold;
  }
}

/// Keeps track of the [RenderHold]s of one render.
class RenderHoldRegistry extends ChangeNotifier {
  final List<RenderHold> _holds = <RenderHold>[];

  /// Labels of the holds that are not released yet.
  List<String> get pendingLabels =>
      List<String>.unmodifiable(_holds.map((RenderHold h) => h.label));

  /// Whether any hold is still pending.
  bool get hasPending => _holds.isNotEmpty;

  void _add(RenderHold hold) {
    _holds.add(hold);
    notifyListeners();
  }

  void _release(RenderHold hold) {
    if (_holds.remove(hold)) notifyListeners();
  }
}

/// Gives [RenderHold.of] the registry of the current render.
class RenderHoldScope extends InheritedWidget {
  /// Provides [registry] to [child]. A null registry turns holds off.
  const RenderHoldScope({
    super.key,
    required this.registry,
    required super.child,
  });

  /// Where holds are recorded, or null to ignore them.
  final RenderHoldRegistry? registry;

  @override
  bool updateShouldNotify(RenderHoldScope oldWidget) =>
      registry != oldWidget.registry;
}
