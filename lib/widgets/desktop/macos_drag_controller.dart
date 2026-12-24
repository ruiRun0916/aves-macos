import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:aves/model/entry/entry.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

class _DropTargetRegistration {
  final GlobalKey key;
  final Future<void> Function(List<AvesEntry> entries, bool copy) onDrop;

  _DropTargetRegistration({required this.key, required this.onDrop});
}

/// A photos-style lifted image card that follows the pointer live.
class _MacosLiftedPhotoCard extends StatelessWidget {
  final List<AvesEntry> entries;
  final ValueListenable<Offset>? positionListenable;

  const _MacosLiftedPhotoCard({
    required this.entries,
    this.positionListenable,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? const Color(0xFF0A84FF) : const Color(0xFF007AFF);

    final child = Material(
      color: Colors.transparent,
      child: SizedBox(
        width: 220,
        height: 220,
        child: Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            Transform.scale(
              scale: 1.06,
              child: Container(
                width: 180,
                height: 180,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.28),
                      blurRadius: 32,
                      spreadRadius: -2,
                      offset: const Offset(0, 14),
                    ),
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.14),
                      blurRadius: 8,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.file(
                    File(entries.first.path ?? ''),
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      color: isDark ? const Color(0xFF2C2C30) : const Color(0xFFE8E8ED),
                      child: Icon(Icons.image_rounded, size: 40, color: Colors.grey),
                    ),
                  ),
                ),
              ),
            ),
            if (entries.length > 1)
              Positioned(
                top: 14,
                right: 14,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white, width: 1.5),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.25),
                        blurRadius: 6,
                      ),
                    ],
                  ),
                  child: Text(
                    '${entries.length} 张',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );

    // SizedBox 220x220, Transform.translate centers it on the pointer without double-offset.
    return IgnorePointer(
      child: Transform.translate(
        offset: const Offset(-110, -110),
        child: child,
      ),
    );
  }
}

class MacosDesktopDragController {
  static final MacosDesktopDragController instance = MacosDesktopDragController._();

  MacosDesktopDragController._();

  final List<AvesEntry> _draggedEntries = [];
  List<AvesEntry> get draggedEntries => List.unmodifiable(_draggedEntries);
  bool get isDragging => _triggered;

  final ValueNotifier<Offset> _positionNotifier = ValueNotifier<Offset>(Offset.zero);
  OverlayEntry? _overlayEntry;
  OverlayEntry? _feedbackEntry;
  final Map<String, _DropTargetRegistration> _targets = {};
  String? _hoveredCode;
  VoidCallback? _onHoverChanged;

  void Function(PointerEvent event)? _pointerListener;
  int? _activePointer;
  Offset? _startPosition;
  bool _triggered = false;
  bool _altPressed = false;
  VoidCallback? _onMoveCompleted;



  void setOnMoveCompleted(VoidCallback callback) => _onMoveCompleted = callback;

  void registerDropTarget({
    required String code,
    required GlobalKey key,
    required Future<void> Function(List<AvesEntry>, bool) onDrop,
  }) {
    _targets[code] = _DropTargetRegistration(key: key, onDrop: onDrop);
  }

  void unregisterDropTarget(String code) {
    _targets.remove(code);
  }

  bool isHovered(String code) => _hoveredCode == code && _triggered;
  bool get isCopyMode => _altPressed;

  void setOnHoverChanged(VoidCallback cb) => _onHoverChanged = cb;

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
      if (_triggered && event is PointerMoveEvent) { }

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
          final dist = (event.position - start).distance;
          if (dist >= 5.0) {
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
    _hoveredCode = null;
    _positionNotifier.value = position;

    // Use HardwareKeyboard / global pointer route for move + up, and insert ONLY
    // a non-blocking transparent feedback overlay so mouse coordinates stay untouched.
    final overlay = _getOverlay();
    if (overlay == null) {
      _cleanupOverlay();
      return;
    }

    _overlayEntry = null;
    _feedbackEntry = OverlayEntry(
      builder: (ctx) {
        return ValueListenableBuilder<Offset>(
          valueListenable: _positionNotifier,
          builder: (_, pos, __) {
            return Positioned(
              left: pos.dx,
              top: pos.dy,
              child: _MacosLiftedPhotoCard(entries: _draggedEntries),
            );
          },
        );
      },
    );
    overlay.insert(_feedbackEntry!);
    _updateDrag(position);
  }

  OverlayState? _getOverlay() {
    final rootContext = WidgetsBinding.instance.rootElement;
    if (rootContext == null) return null;
    final navigator = Navigator.maybeOf(rootContext, rootNavigator: true);
    if (navigator?.overlay != null) return navigator!.overlay!;
    final states = rootContext.visitChildElements;
    return _findFirstOverlay(rootContext);
  }

  OverlayState? _findFirstOverlay(Element element) {
    OverlayState? result;
    element.visitChildElements((child) {
      if (result != null) return;
      if (child is StatefulElement && child.state is OverlayState) {
        result = (child.state as OverlayState);
        return;
      }
      final found = _findFirstOverlay(child);
      if (found != null) result = found;
    });
    return result;
  }

  void _updateDrag(Offset position) {
    _positionNotifier.value = position;
    _altPressed = HardwareKeyboard.instance.isAltPressed;

    // Live hit-test against RenderBoxes of registered drop target keys.
    String? hovered;
    for (final entry in _targets.entries) {
      final ctx = entry.value.key.currentContext;
      if (ctx == null || !ctx.mounted) continue;
      final renderObject = ctx.findRenderObject();
      if (renderObject is! RenderBox || !renderObject.hasSize) continue;
      final topLeft = renderObject.localToGlobal(Offset.zero);
      final rect = topLeft & renderObject.size;
      if (rect.contains(position)) {
        hovered = entry.key;
        break;
      }
    }

    if (hovered != _hoveredCode) {
      _hoveredCode = hovered;
      _onHoverChanged?.call();
    }
  }

  void _cleanupOverlay() {
    _feedbackEntry?.remove();
    _feedbackEntry = null;
    _overlayEntry?.remove();
    _overlayEntry = null;
    final old = _hoveredCode;
    _hoveredCode = null;
    _draggedEntries.clear();
    _triggered = false;
    _activePointer = null;
    _cancelPending();
    if (old != null) _onHoverChanged?.call();
  }

  void _abortDrag() => _cleanupOverlay();

  void _finishDrag(Offset position) {
    final target = _hoveredCode;
    final dropped = List<AvesEntry>.from(_draggedEntries);
    final copy = _altPressed;
    final onCompleted = _onMoveCompleted;
    _cleanupOverlay();
    if (target == null || dropped.isEmpty) return;
    final reg = _targets[target];
    if (reg == null) return;
    // Re-fetch handler in case unregistered during rebuild; handler is pure.
    reg.onDrop(dropped, copy).then((_) {
      onCompleted?.call();
    });
  }
}
