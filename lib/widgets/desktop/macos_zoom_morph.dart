import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

enum _MorphMode { zoom, viewSwitch, layoutSwitch }

/// Controller that drives 120fps Apple Photos GPU-accelerated transitions on the gallery viewport:
/// - **Column Zoom Morph (`⌘+` / `⌘-` / Zoom Slider)**: captures an instant zero-copy GPU snapshot
///   of the old density (`toImageSync`), commits the new layout ONCE (zero per-frame relayout jank),
///   and cross-zooms outgoing `1.0 → ratio` while incoming glides `1/ratio → 1.0`!
/// - **Album / Sidebar View Switch**: smooth GPU cross-fade + subtle vertical glide.
/// - **Layout Switch (`瀑布流` / `方格` / `列表`)**: smooth GPU cross-fade + subtle scale morph.
class MacosGridTransitionController {
  _MacosGridTransitionLayerState? _state;

  void _attach(_MacosGridTransitionLayerState state) => _state = state;

  void _detach(_MacosGridTransitionLayerState state) {
    if (identical(_state, state)) _state = null;
  }

  /// Captures the current rendered grid on GPU and triggers a silky Apple Photos zoom morph.
  void triggerZoomMorph(double oldExtent, double newExtent) {
    _state?._triggerZoomMorph(oldExtent, newExtent);
  }

  /// Captures the current rendered view and cross-fades cleanly into the next album/filter view.
  void triggerViewSwitch() {
    _state?._triggerViewSwitch();
  }

  /// Captures the current layout and morphs cleanly when switching Mosaic / Grid / List.
  void triggerLayoutSwitch() {
    _state?._triggerLayoutSwitch();
  }
}

class MacosGridTransitionLayer extends StatefulWidget {
  final MacosGridTransitionController controller;
  final Widget child;

  const MacosGridTransitionLayer({
    super.key,
    required this.controller,
    required this.child,
  });

  @override
  State<MacosGridTransitionLayer> createState() => _MacosGridTransitionLayerState();
}

class _MacosGridTransitionLayerState extends State<MacosGridTransitionLayer> with SingleTickerProviderStateMixin {
  final GlobalKey _boundaryKey = GlobalKey();
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  );
  late final CurvedAnimation _curved = CurvedAnimation(
    parent: _anim,
    curve: Curves.easeOutQuart,
  );

  ui.Image? _outgoingSnapshot;
  double _snapshotDpr = 1.0;
  _MorphMode _mode = _MorphMode.zoom;
  double _zoomRatio = 1.0;

  @override
  void initState() {
    super.initState();
    widget.controller._attach(this);
    _anim.addStatusListener(_onAnimStatus);
  }

  @override
  void didUpdateWidget(covariant MacosGridTransitionLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller._detach(this);
      widget.controller._attach(this);
    }
  }

  @override
  void dispose() {
    widget.controller._detach(this);
    _anim.removeStatusListener(_onAnimStatus);
    _disposeSnapshot();
    _curved.dispose();
    _anim.dispose();
    super.dispose();
  }

  void _onAnimStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed || status == AnimationStatus.dismissed) {
      _disposeSnapshot();
      if (mounted) setState(() {});
    }
  }

  void _disposeSnapshot() {
    _outgoingSnapshot?.dispose();
    _outgoingSnapshot = null;
  }

  ui.Image? _captureGpuSnapshot() {
    try {
      final ro = _boundaryKey.currentContext?.findRenderObject();
      if (ro is! RenderRepaintBoundary || !ro.hasSize || ro.size.isEmpty) return null;
      // Avoid capturing if boundary hasn't painted yet (e.g. first frame / unit test)
      if (ro.debugNeedsPaint) return null;
      final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
      _snapshotDpr = dpr;
      return ro.toImageSync(pixelRatio: dpr);
    } catch (_) {
      return null;
    }
  }

  void _triggerZoomMorph(double oldExtent, double newExtent) {
    if (!mounted || oldExtent <= 0 || newExtent <= 0) return;
    final ratio = (newExtent / oldExtent).clamp(0.62, 1.62);
    if ((ratio - 1.0).abs() < 0.015) return;

    final snap = _captureGpuSnapshot();
    _disposeSnapshot();
    _outgoingSnapshot = snap;
    _mode = _MorphMode.zoom;
    _zoomRatio = ratio;
    _anim.duration = const Duration(milliseconds: 280);
    _anim.forward(from: 0.0);
    setState(() {});
  }

  void _triggerViewSwitch() {
    if (!mounted) return;
    final snap = _captureGpuSnapshot();
    _disposeSnapshot();
    _outgoingSnapshot = snap;
    _mode = _MorphMode.viewSwitch;
    _zoomRatio = 1.0;
    _anim.duration = const Duration(milliseconds: 210);
    _anim.forward(from: 0.0);
    setState(() {});
  }

  void _triggerLayoutSwitch() {
    if (!mounted) return;
    final snap = _captureGpuSnapshot();
    _disposeSnapshot();
    _outgoingSnapshot = snap;
    _mode = _MorphMode.layoutSwitch;
    _zoomRatio = 1.0;
    _anim.duration = const Duration(milliseconds: 230);
    _anim.forward(from: 0.0);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final childBoundary = RepaintBoundary(
      key: _boundaryKey,
      child: widget.child,
    );

    if (!_anim.isAnimating && _outgoingSnapshot == null) {
      return childBoundary;
    }

    return AnimatedBuilder(
      animation: _curved,
      child: childBoundary,
      builder: (context, liveGrid) {
        final t = _curved.value;
        final snap = _outgoingSnapshot;

        Widget incoming = liveGrid!;
        Widget? outgoing;

        switch (_mode) {
          case _MorphMode.zoom:
            // Incoming new density glides smoothly from old visual scale (1/ratio) -> 1.0
            final inScale = ui.lerpDouble(1.0 / _zoomRatio, 1.0, t)!;
            final inOpacity = (0.30 + 0.70 * t).clamp(0.0, 1.0);
            incoming = Opacity(
              opacity: inOpacity,
              child: Transform.scale(
                scale: inScale,
                alignment: Alignment.topCenter,
                filterQuality: FilterQuality.medium,
                child: liveGrid,
              ),
            );
            if (snap != null) {
              // Outgoing old density scales cleanly from 1.0 -> ratio while dissolving out
              final outScale = ui.lerpDouble(1.0, _zoomRatio, t)!;
              final outOpacity = (1.0 - t).clamp(0.0, 1.0);
              outgoing = IgnorePointer(
                child: Opacity(
                  opacity: outOpacity,
                  child: Transform.scale(
                    scale: outScale,
                    alignment: Alignment.topCenter,
                    filterQuality: FilterQuality.medium,
                    child: RawImage(
                      image: snap,
                      scale: _snapshotDpr,
                      fit: BoxFit.fill,
                    ),
                  ),
                ),
              );
            }
          case _MorphMode.viewSwitch:
            final inDy = ui.lerpDouble(10.0, 0.0, t)!;
            incoming = Opacity(
              opacity: t.clamp(0.0, 1.0),
              child: Transform.translate(
                offset: Offset(0, inDy),
                child: liveGrid,
              ),
            );
            if (snap != null) {
              outgoing = IgnorePointer(
                child: Opacity(
                  opacity: (1.0 - t).clamp(0.0, 1.0),
                  child: RawImage(
                    image: snap,
                    scale: _snapshotDpr,
                    fit: BoxFit.fill,
                  ),
                ),
              );
            }
          case _MorphMode.layoutSwitch:
            final inScale = ui.lerpDouble(0.975, 1.0, t)!;
            incoming = Opacity(
              opacity: (0.25 + 0.75 * t).clamp(0.0, 1.0),
              child: Transform.scale(
                scale: inScale,
                alignment: Alignment.topCenter,
                child: liveGrid,
              ),
            );
            if (snap != null) {
              final outScale = ui.lerpDouble(1.0, 1.025, t)!;
              outgoing = IgnorePointer(
                child: Opacity(
                  opacity: (1.0 - t).clamp(0.0, 1.0),
                  child: Transform.scale(
                    scale: outScale,
                    alignment: Alignment.topCenter,
                    child: RawImage(
                      image: snap,
                      scale: _snapshotDpr,
                      fit: BoxFit.fill,
                    ),
                  ),
                ),
              );
            }
        }

        return ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              incoming,
              if (outgoing != null) Positioned.fill(child: outgoing),
            ],
          ),
        );
      },
    );
  }
}
