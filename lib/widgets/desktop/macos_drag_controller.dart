import 'dart:async';
import 'dart:ui';

import 'package:aves/model/entry/entry.dart';
import 'package:aves/widgets/desktop/macos_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

/// Global pointer-level drag controller for macOS.
///
/// Flutter's gesture arena is bypassed on purpose: `CustomScrollView` and
/// `AGestureDetector` otherwise claim mouse drags before `Draggable` can win.
/// Here a raw global pointer route watches for >4px mouse movement; once
/// detected, an opaque transparent overlay captures all pointer events so the
/// scroll view cannot scroll, and hit-tests the sidebar drop zones directly.
class MacosDesktopDragController {
  static final MacosDesktopDragController instance = MacosDesktopDragController._();

  MacosDesktopDragController._();

  final List<AvesEntry> _draggedEntries = [];
  List<AvesEntry> get draggedEntries => List.unmodifiable(_draggedEntries);
  bool get isDragging => _triggered;

  OverlayEntry? _overlayEntry;
  OverlayEntry? _feedbackEntry;
  String? _hoveredDropCode;
  final Map<String, Rect> _dropRects = {};
  final Map<String, State<StatefulWidget>> _dropZones = {};
  final Map<String, Future<void> Function(List<AvesEntry>, bool)> _dropHandlers = {};

  void Function(PointerEvent event)? _pointerListener;
  int? _activePointer;
  Offset? _startPosition;
  bool _triggered = false;
  bool _altPressed = false;
  VoidCallback? _onMoveCompleted;

  void setOnMoveCompleted(VoidCallback callback) => _onMoveCompleted = callback;

  void registerDropZone({
    required String code,
    required State<StatefulWidget> state,
    required Rect rect,
    required Future<void> Function(List<AvesEntry>, bool) handler,
  }) {
    _dropZones[code] = state;
    _dropRects[code] = rect;
    _dropHandlers[code] = handler;
  }

  void unregisterDropZone(String code) {
    _dropZones.remove(code);
    _dropRects.remove(code);
    _dropHandlers.remove(code);
  }

  bool isHovered(String code) => _hoveredDropCode == code && _triggered;
  bool get isCopyMode => _altPressed;

  /// Called on PointerDownEvent of a tile. Arms a potential drag.
  void armDrag(List<AvesEntry> entries, Offset pointerDownPosition) {
    if (entries.isEmpty) return;
    _cancelPending();
    _pendingEntries = List.unmodifiable(entries);
    _startPosition = pointerDownPosition;
    _altPressed = HardwareKeyboard.instance.isAltPressed;
    _attachListener();
  }

  List<AvesEntry>? _pendingEntries;
  bool _pendingAttached = false;

  void _cancelPending() {
    _pendingEntries = null;
    _startPosition = null;
    _detachListener();
  }

  void _attachListener() {
    if (_pendingAttached) return;
    _pendingAttached = true;
    _pointerListener = (PointerEvent event) {
      if (event is! PointerMoveEvent && event is! PointerUpEvent && event is! PointerCancelEvent) return;

      if (!_triggered) {
        final pending = _pendingEntries;
        final start = _startPosition;
        if (pending == null || start == null) {
          _cancelPending();
          return;
        }
        if (event is PointerMoveEvent) {
          if (_activePointer == null) _activePointer = event.pointer;
          if (event.pointer != _activePointer) return;
          if ((event.position - start).distance >= 4.0) {
            _beginDrag(pending, event.position);
          }
        } else if (event is PointerUpEvent || event is PointerCancelEvent) {
          if (_activePointer == null || event.pointer == _activePointer) {
            _cancelPending();
          }
        }
        return;
      }

      if (event.pointer != _activePointer) return;
      if (event is PointerMoveEvent) {
        _altPressed = HardwareKeyboard.instance.isAltPressed;
        _updateDrag(event.position);
      } else if (event is PointerUpEvent) {
        _updateDrag(event.position);
        _finishDrag(event.position);
      } else if (event is PointerCancelEvent) {
        _abortDrag();
      }
    };
    GestureBinding.instance.pointerRouter.addGlobalRoute(_pointerListener!);
  }

  void _detachListener() {
    if (_pointerListener != null) {
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_pointerListener!);
      _pointerListener = null;
    }
    _pendingAttached = false;
    _activePointer = null;
  }

  void _beginDrag(List<AvesEntry> entries, Offset position) {
    _draggedEntries
      ..clear()
      ..addAll(entries);
    _triggered = true;
    _pendingEntries = null;
    _startPosition = null;
    _hoveredDropCode = null;

    final overlay = Navigator.of(WidgetsBinding.instance.rootElement!, rootNavigator: true).overlay;
    if (overlay == null) {
      _cleanupOverlay();
      return;
    }

    // Opaque full-screen overlay absorbs pointer events so the grid cannot scroll.
    _overlayEntry = OverlayEntry(
      builder: (ctx) => Listener(
        behavior: HitTestBehavior.opaque,
        child: const ColoredBox(color: Color(0x00000000)),
      ),
    );
    overlay.insert(_overlayEntry!);

    _feedbackEntry = OverlayEntry(
      builder: (ctx) {
        return Positioned(
          left: position.dx - 37,
          top: position.dy - 37,
          child: IgnorePointer(
            child: MacosDragFeedback(entries: _draggedEntries),
          ),
        );
      },
    );
    overlay.insert(_feedbackEntry!);
    _updateDrag(position);
  }

  void _updateDrag(Offset position) {
    _feedbackEntry?.markNeedsBuild();
    String? hovered;
    for (final entry in _dropRects.entries) {
      if (entry.value.contains(position)) {
        hovered = entry.key;
        break;
      }
    }
    if (hovered != _hoveredDropCode) {
      final old = _hoveredDropCode;
      _hoveredDropCode = hovered;
      if (old != null) _notifyDropZone(old);
      if (hovered != null) _notifyDropZone(hovered);
    }
  }

  void _notifyDropZone(String code) {
    final state = _dropZones[code];
    if (state != null && state.mounted) {
      state.setState(() {});
    }
  }

  void _cleanupOverlay() {
    _feedbackEntry?.remove();
    _feedbackEntry = null;
    _overlayEntry?.remove();
    _overlayEntry = null;
    final hovered = _hoveredDropCode;
    _hoveredDropCode = null;
    if (hovered != null) _notifyDropZone(hovered);
    _dropRects.clear();
    _draggedEntries.clear();
    _triggered = false;
    _activePointer = null;
    _cancelPending();
  }

  void _abortDrag() => _cleanupOverlay();

  void _finishDrag(Offset position) {
    final target = _hoveredDropCode;
    final dropped = List<AvesEntry>.from(_draggedEntries);
    final copy = _altPressed;
    final onCompleted = _onMoveCompleted;
    _cleanupOverlay();
    if (target == null || dropped.isEmpty) return;
    final handler = _dropHandlers[target];
    if (handler == null) return;
    final future = handler(dropped, copy);
    future.then((_) => onCompleted?.call());
  }
}
