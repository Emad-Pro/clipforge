import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// A widget tree that lives outside the screen.
///
/// It has its own build owner and pipeline owner, so building, laying out
/// and painting it never touches the app's visible frames. The renderer
/// drives it one video frame at a time.
class OffscreenStage {
  /// Creates a stage of [size] logical pixels, attached to [view] only for
  /// the platform settings that render objects read from it.
  OffscreenStage({required ui.FlutterView view, required this.size})
      : _boundary = RenderRepaintBoundary() {
    _renderView = RenderView(
      view: view,
      configuration: ViewConfiguration(
        logicalConstraints: BoxConstraints.tight(size),
        physicalConstraints: BoxConstraints.tight(size),
      ),
      child: RenderPositionedBox(child: _boundary),
    );
    _pipelineOwner.rootNode = _renderView;
    _renderView.prepareInitialFrame();
  }

  /// Logical size of the stage.
  final Size size;

  final RenderRepaintBoundary _boundary;
  late final RenderView _renderView;
  final PipelineOwner _pipelineOwner = PipelineOwner();
  final BuildOwner _buildOwner = BuildOwner(focusManager: FocusManager());
  RenderObjectToWidgetElement<RenderBox>? _root;
  bool _disposed = false;

  /// Puts [widget] on the stage. Call it once.
  void mount(Widget widget) {
    assert(_root == null, 'mount() was called twice');
    _root = RenderObjectToWidgetAdapter<RenderBox>(
      container: _boundary,
      child: widget,
    ).attachToRenderTree(_buildOwner);
  }

  /// Rebuilds the widgets that changed since the last call.
  void build() {
    final RenderObjectToWidgetElement<RenderBox>? root = _root;
    if (root == null) return;
    _buildOwner.buildScope(root);
  }

  /// Rebuilds, then lays out and paints everything that changed.
  void flush() {
    build();
    _buildOwner.finalizeTree();
    _pipelineOwner
      ..flushLayout()
      ..flushCompositingBits()
      ..flushPaint();
  }

  /// The picture on the stage, [pixelRatio] physical pixels per logical
  /// pixel. Call [flush] first.
  Future<ui.Image> capture(double pixelRatio) =>
      _boundary.toImage(pixelRatio: pixelRatio);

  /// Takes the widgets off the stage and frees their resources.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final RenderObjectToWidgetElement<RenderBox>? root = _root;
    if (root != null) {
      RenderObjectToWidgetAdapter<RenderBox>(container: _boundary)
          .attachToRenderTree(_buildOwner, root);
      _buildOwner
        ..buildScope(root)
        ..finalizeTree();
    }
    _pipelineOwner.rootNode = null;
    _renderView.child = null;
    _boundary.dispose();
    _pipelineOwner.dispose();
  }
}
