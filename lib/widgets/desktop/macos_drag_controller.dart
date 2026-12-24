import 'dart:async';
import 'dart:io';

import 'package:aves/model/entry/entry.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

class _DropTargetRegistration {
  final GlobalKey key;
  final Future<void> Function(List<AvesEntry> entries, bool copy) onDrop;

  _DropTargetRegistration({required this.key, required this.onDrop});
}

/// Apple Photos native-style drag card:
/// - To the right of the sidebar divider (inside grid): matches the EXACT tile [originSize].
/// - Crossing to the left of the sidebar divider: smoothly shrinks to a crisp 56x56 rounded thumbnail
///   so albums underneath remain clearly visible; expands back to [originSize] when moved right again.
/// - Decodes thumbnail via [ResizeImage] (280px) so dragging 10MB+ illustrations has ZERO UI hitch.
/// - Displays a live green `+` copy badge when holding Option (⌥), and a blue count badge on multi-drag.
class _MacosLiftedPhotoCard extends StatelessWidget {
  final List<AvesEntry> entries;
  final Size originSize;
  final bool overSidebar;
  final bool copyMode;

  const _MacosLiftedPhotoCard({
    required this.entries,
    required this.originSize,
    required this.overSidebar,
    required this.copyMode,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? const Color(0xFF0A84FF) : const Color(0xFF007AFF);

    final targetWidth = overSidebar ? 56.0 : originSize.width.clamp(64.0, 320.0);
    final targetHeight = overSidebar ? 56.0 : originSize.height.clamp(64.0, 320.0);
    final path = entries.first.path ?? '';

    return IgnorePointer(
      child: AnimatedAlign(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        alignment: Alignment.center,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            // Subtle fanned backing card for multi-selection drag
            if (entries.length > 1)
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                width: targetWidth * 0.94,
                height: targetHeight * 0.94,
                transformAlignment: Alignment.center,
                transform: Matrix4.identity()..rotateZ(overSidebar ? 0.10 : 0.045),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF3A3A40) : Colors.white,
                  borderRadius: BorderRadius.circular(overSidebar ? 8 : 4),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.75), width: 1.2),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.2),
                      blurRadius: 12,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
              ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              width: targetWidth,
              height: targetHeight,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(overSidebar ? 8 : 3),
                border: Border.all(
                  color: overSidebar ? Colors.white : Colors.white.withValues(alpha: 0.8),
                  width: overSidebar ? 1.5 : 1.0,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: overSidebar ? 0.28 : 0.22),
                    blurRadius: overSidebar ? 18 : 16,
                    offset: Offset(0, overSidebar ? 8 : 7),
                  ),
                ],
              ),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(overSidebar ? 6.5 : 2),
                      child: path.isNotEmpty
                          ? Image(
                              image: ResizeImage(FileImage(File(path)), width: 280),
                              fit: BoxFit.cover,
                              gaplessPlayback: true,
                              errorBuilder: (_, __, ___) => _placeholder(isDark),
                            )
                          : _placeholder(isDark),
                    ),
                  ),
                  if (entries.length > 1)
                    Positioned(
                      top: -8,
                      right: -8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: accent,
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(color: Colors.white, width: 1.5),
                          boxShadow: [
                            BoxShadow(color: Colors.black.withValues(alpha: 0.24), blurRadius: 5),
                          ],
                        ),
                        child: Text(
                          '${entries.length}',
                          style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  if (copyMode)
                    Positioned(
                      bottom: -7,
                      right: -7,
                      child: Container(
                        width: 20,
                        height: 20,
                        decoration: BoxDecoration(
                          color: const Color(0xFF34C759),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 1.5),
                          boxShadow: [
                            BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 4),
                          ],
                        ),
                        child: const Icon(Icons.add_rounded, size: 14, color: Colors.white),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _placeholder(bool isDark) => Container(
        color: isDark ? const Color(0xFF2C2C30) : const Color(0xFFE8E8ED),
        child: const Icon(Icons.image_rounded, color: Colors.grey),
      );
}

class MacosDesktopDragController {
  static final MacosDesktopDragController instance = MacosDesktopDragController._();

  MacosDesktopDragController._();

  final List<AvesEntry> _draggedEntries = [];
  List<AvesEntry> get draggedEntries => List.unmodifiable(_draggedEntries);
  bool get isDragging => _triggered;

  final ValueNotifier<Offset> _positionNotifier = ValueNotifier<Offset>(Offset.zero);
  final ValueNotifier<bool> _copyModeNotifier = ValueNotifier<bool>(false);
  Size _originSize = const Size(160, 160);
  double? sidebarRightEdge;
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

  void armDrag(List<AvesEntry> entries, Offset pointerDownPosition, {Size? originSize}) {
    if (entries.isEmpty) return;
    _cancelPending();
    _pendingEntries = List.unmodifiable(entries);
    _startPosition = pointerDownPosition;
    if (originSize != null && originSize.width > 0) _originSize = originSize;
    _setCopyMode(HardwareKeyboard.instance.isAltPressed);
    _attachListener();
  }

  List<AvesEntry>? _pendingEntries;
  bool _pendingAttached = false;

  void _setCopyMode(bool value) {
    if (_altPressed != value) {
      _altPressed = value;
      _copyModeNotifier.value = value;
      if (_hoveredCode != null) _onHoverChanged?.call();
    }
  }

  bool _onModifierKey(KeyEvent event) {
    if (!_triggered) return false;
    _setCopyMode(HardwareKeyboard.instance.isAltPressed);
    return false;
  }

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
          _activePointer ??= event.pointer;
          if (event.pointer != _activePointer) return;
          final dist = (event.position - start).distance;
          if (dist >= 6.0) {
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
        _setCopyMode(HardwareKeyboard.instance.isAltPressed);
        _updateDrag(event.position);
      } else if (event is PointerUpEvent) {
        _updateDrag(event.position);
        _finishDrag(event.position);
      } else if (event is PointerCancelEvent) {
        _abortDrag();
      }
    };
    GestureBinding.instance.pointerRouter.addGlobalRoute(_pointerListener!);
    HardwareKeyboard.instance.addHandler(_onModifierKey);
  }

  void _detachListener() {
    if (_pointerListener != null) {
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_pointerListener!);
      _pointerListener = null;
    }
    HardwareKeyboard.instance.removeHandler(_onModifierKey);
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

    final overlay = _getOverlay();
    if (overlay == null) {
      _cleanupOverlay();
      return;
    }

    _feedbackEntry = OverlayEntry(
      builder: (ctx) {
        return ListenableBuilder(
          listenable: Listenable.merge([_positionNotifier, _copyModeNotifier]),
          builder: (_, __) {
            final pos = _positionNotifier.value;
            final edge = sidebarRightEdge;
            final overSidebar = edge != null && edge > 0 && pos.dx < edge;
            final boxW = overSidebar ? 56.0 : _originSize.width.clamp(64.0, 320.0);
            final boxH = overSidebar ? 56.0 : _originSize.height.clamp(64.0, 320.0);
            return Positioned(
              left: pos.dx,
              top: pos.dy,
              child: Transform.translate(
                offset: Offset(-boxW / 2, -boxH / 2),
                child: SizedBox(
                  width: boxW,
                  height: boxH,
                  child: OverflowBox(
                    alignment: Alignment.center,
                    minWidth: 0,
                    minHeight: 0,
                    maxWidth: 400,
                    maxHeight: 400,
                    child: _MacosLiftedPhotoCard(
                      entries: _draggedEntries,
                      originSize: _originSize,
                      overSidebar: overSidebar,
                      copyMode: _copyModeNotifier.value,
                    ),
                  ),
                ),
              ),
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
    return _findFirstOverlay(rootContext);
  }

  OverlayState? _findFirstOverlay(Element element) {
    OverlayState? result;
    element.visitChildElements((child) {
      if (result != null) return;
      if (child is StatefulElement && child.state is OverlayState) {
        result = child.state as OverlayState;
        return;
      }
      final found = _findFirstOverlay(child);
      if (found != null) result = found;
    });
    return result;
  }

  void _updateDrag(Offset position) {
    _positionNotifier.value = position;
    _setCopyMode(HardwareKeyboard.instance.isAltPressed);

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
    reg.onDrop(dropped, copy).then((_) {
      onCompleted?.call();
    });
  }
}
