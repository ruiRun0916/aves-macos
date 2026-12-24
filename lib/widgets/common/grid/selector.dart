import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:aves/model/selection.dart';
import 'package:aves/model/settings/settings.dart';
import 'package:aves/widgets/common/basic/gestures/gesture_detector.dart';
import 'package:aves/widgets/common/extensions/build_context.dart';
import 'package:aves/widgets/common/extensions/media_query.dart';
import 'package:aves/widgets/common/grid/sections/list_layout.dart';
import 'package:aves/widgets/desktop/macos_ui.dart';
import 'package:aves_utils/aves_utils.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class GridSelectionGestureDetector<T> extends StatefulWidget {
  final GlobalKey scrollableKey;
  final bool selectable;
  final List<T> items;
  final ScrollController scrollController;
  final ValueNotifier<double> appBarHeightNotifier;
  final Widget child;

  const new({
    super.key,
    required this.scrollableKey,
    this.selectable = true,
    required this.items,
    required this.scrollController,
    required this.appBarHeightNotifier,
    required this.child,
  });

  @override
  State<GridSelectionGestureDetector<T>> createState() => _GridSelectionGestureDetectorState<T>();
}

class _GridSelectionGestureDetectorState<T> extends State<GridSelectionGestureDetector<T>> {
  bool _pressing = false, _selecting = false;
  late int _fromIndex, _lastToIndex;
  late Offset _localPosition;
  late EdgeInsets _scrollableInsets;
  late double _scrollSpeedFactor;
  Timer? _selectionUpdateTimer;
  Timer? _scrollMonitoringTimer;
  var _isScrolling = false;

  // Desktop marquee box selection state
  Offset? _marqueeStartLayout;
  Offset? _marqueeCurrentLocal;
  Rect? _marqueeViewportRect;
  Set<T> _marqueeBaseSelection = {};
  Timer? _marqueeScrollTimer;
  double _marqueeScrollSpeed = 0;

  List<T> get items => widget.items;

  ScrollController get scrollController => widget.scrollController;

  double get appBarHeight => widget.appBarHeightNotifier.value;

  double get scrollableWidth {
    final scrollableContext = widget.scrollableKey.currentContext!;
    final scrollableBox = scrollableContext.findRenderObject() as RenderBox;
    // not the same as `MediaQuery.size.width`, because of screen insets/padding
    return scrollableBox.size.width;
  }

  static const double _scrollEdgeRatio = .15;
  static const double _scrollMaxPixelPerSecond = 600.0;
  static const Duration _scrollUpdateInterval = Duration(milliseconds: 100);

  @override
  void initState() {
    super.initState();
    _registerWidget(widget);
  }

  @override
  void didUpdateWidget(covariant GridSelectionGestureDetector<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    _unregisterWidget(oldWidget);
    _registerWidget(widget);
  }

  @override
  void dispose() {
    _unregisterWidget(widget);
    _stopScrollMonitoringTimer();
    _marqueeScrollTimer?.cancel();
    super.dispose();
  }

  void _registerWidget(GridSelectionGestureDetector<T> widget) {
    widget.scrollController.addListener(_onScrollChanged);
  }

  void _unregisterWidget(GridSelectionGestureDetector<T> widget) {
    widget.scrollController.removeListener(_onScrollChanged);
  }

  @override
  Widget build(BuildContext context) {
    final selectable = widget.selectable;
    Widget content = AGestureDetector(
      onLongPressStart: selectable
          ? (details) {
              if (_isScrolling) return;

              final fromItem = _getItemAt(details.localPosition);
              if (fromItem == null) return;

              Feedback.forLongPress(context);
              final selection = context.read<Selection<T>>();
              selection.toggleSelection(fromItem);
              _selecting = selection.isSelected([fromItem]);
              _fromIndex = items.indexOf(fromItem);
              _lastToIndex = _fromIndex;
              _scrollableInsets = EdgeInsets.only(
                top: appBarHeight,
                bottom: context.read<MediaQueryData>().safeBottomPadding,
              );
              _scrollSpeedFactor = 0;
              _pressing = true;
            }
          : null,
      onLongPressMoveUpdate: selectable
          ? (details) {
              if (!_pressing) return;
              _localPosition = details.localPosition;
              _onLongPressUpdate();
            }
          : null,
      onLongPressEnd: selectable
          ? (details) {
              if (!_pressing) return;
              _setScrollSpeed(0);
              _pressing = false;
            }
          : null,
      onTapUp: selectable && context.select<Selection<T>, bool>((selection) => selection.isSelecting)
          ? (details) {
              if (_isScrolling) return;

              final item = _getItemAt(details.localPosition);
              if (item == null) return;

              final selection = context.read<Selection<T>>();
              selection.toggleSelection(item);
            }
          : null,
      longPressTimeout: settings.longPressTimeout,
      child: widget.child,
    );

    if (Platform.isMacOS && selectable) {
      content = Stack(
        children: [
          RawGestureDetector(
            behavior: HitTestBehavior.translucent,
            gestures: {
              _ConditionalPanGestureRecognizer: GestureRecognizerFactoryWithHandlers<_ConditionalPanGestureRecognizer>(
                () => _ConditionalPanGestureRecognizer(
                  debugOwner: this,
                  allowPointer: _shouldAllowMarquee,
                ),
                (instance) {
                  instance
                    ..onStart = _onMarqueeStart
                    ..onUpdate = _onMarqueeUpdate
                    ..onEnd = (_) {
                      _onMarqueeEnd();
                    }
                    ..onCancel = () {
                      _onMarqueeEnd();
                    };
                },
              ),
            },
            child: content,
          ),
          if (_marqueeViewportRect != null)
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _MacosMarqueePainter(
                    rect: _marqueeViewportRect!,
                    accent: MacosPalette.of(context).accent,
                  ),
                ),
              ),
            ),
        ],
      );
    }

    return content;
  }

  bool _shouldAllowMarquee(PointerEvent event) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return false;
    final local = box.globalToLocal(event.position);
    if (HardwareKeyboard.instance.isShiftPressed) return true;

    final item = _getItemAt(local);
    if (item == null) return true;

    final selection = context.read<Selection<T>>();
    if (selection.isSelecting && !selection.isSelected([item])) {
      return true;
    }
    return false;
  }

  void _onMarqueeStart(DragStartDetails details) {
    if (!scrollController.hasClients) return;
    final local = details.localPosition;
    _marqueeStartLayout = Offset(local.dx, local.dy + scrollController.offset - appBarHeight);
    _marqueeCurrentLocal = local;
    final selection = context.read<Selection<T>>();
    final additive = HardwareKeyboard.instance.isShiftPressed || HardwareKeyboard.instance.isMetaPressed;
    _marqueeBaseSelection = additive ? Set<T>.from(selection.selectedItems) : <T>{};
    if (!selection.isSelecting) {
      selection.select();
    }
    _updateMarqueeSelection();
  }

  void _onMarqueeUpdate(DragUpdateDetails details) {
    if (_marqueeStartLayout == null || !scrollController.hasClients) return;
    _marqueeCurrentLocal = details.localPosition;
    _updateMarqueeEdgeScroll(details.localPosition.dy);
    _updateMarqueeSelection();
  }

  void _onMarqueeEnd() {
    _marqueeScrollTimer?.cancel();
    _marqueeScrollTimer = null;
    _marqueeScrollSpeed = 0;
    if (_marqueeStartLayout == null && _marqueeViewportRect == null) return;
    final selection = context.read<Selection<T>>();
    if (selection.isSelecting && selection.selectedItemCount == 0) {
      selection.browse();
    }
    setState(() {
      _marqueeStartLayout = null;
      _marqueeCurrentLocal = null;
      _marqueeViewportRect = null;
    });
  }

  void _updateMarqueeEdgeScroll(double localDy) {
    if (!scrollController.hasClients) return;
    final viewportHeight = scrollController.position.viewportDimension;
    const edgeZone = 44.0;
    double speed = 0;
    if (localDy < edgeZone) {
      speed = -((edgeZone - localDy) / edgeZone).clamp(0.1, 1.0) * 14.0;
    } else if (localDy > viewportHeight - edgeZone) {
      speed = ((localDy - (viewportHeight - edgeZone)) / edgeZone).clamp(0.1, 1.0) * 14.0;
    }
    _marqueeScrollSpeed = speed;
    if (speed == 0) {
      _marqueeScrollTimer?.cancel();
      _marqueeScrollTimer = null;
      return;
    }
    _marqueeScrollTimer ??= Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (!mounted || !scrollController.hasClients || _marqueeScrollSpeed == 0) return;
      final next = (scrollController.offset + _marqueeScrollSpeed).clamp(
        0.0,
        scrollController.position.maxScrollExtent,
      );
      if (next != scrollController.offset) {
        scrollController.jumpTo(next);
        _updateMarqueeSelection();
      }
    });
  }

  void _updateMarqueeSelection() {
    final startLayout = _marqueeStartLayout;
    final currentLocal = _marqueeCurrentLocal;
    if (startLayout == null || currentLocal == null || !scrollController.hasClients) return;

    final currentLayout = Offset(
      currentLocal.dx,
      currentLocal.dy + scrollController.offset - appBarHeight,
    );
    var layoutRect = Rect.fromPoints(startLayout, currentLayout);
    if (context.isRtl) {
      final w = scrollableWidth;
      layoutRect = Rect.fromLTRB(w - layoutRect.right, layoutRect.top, w - layoutRect.left, layoutRect.bottom);
    }

    final sectionedListLayout = context.read<SectionedListLayout<T>>();
    final hit = <T>{};
    for (final sl in sectionedListLayout.sectionLayouts) {
      if (sl.maxOffset < layoutRect.top || sl.minOffset > layoutRect.bottom) continue;
      final sectionItems = sectionedListLayout.sections[sl.sectionKey];
      if (sectionItems == null) continue;
      for (final item in sectionItems) {
        final rect = sectionedListLayout.getTileRect(item);
        if (rect != null && rect.overlaps(layoutRect)) {
          hit.add(item);
        }
      }
    }

    final selection = context.read<Selection<T>>();
    final target = <T>{..._marqueeBaseSelection, ...hit};
    final current = selection.selectedItems;
    final toAdd = target.difference(current);
    final toRemove = current.difference(target);
    if (toAdd.isNotEmpty) selection.addToSelection(toAdd);
    if (toRemove.isNotEmpty) selection.removeFromSelection(toRemove);

    final startViewport = Offset(
      startLayout.dx,
      startLayout.dy - scrollController.offset + appBarHeight,
    );
    setState(() {
      _marqueeViewportRect = Rect.fromPoints(startViewport, currentLocal);
    });
  }

  void _onScrollChanged() {
    _isScrolling = true;
    _stopScrollMonitoringTimer();
    _scrollMonitoringTimer = Timer(settings.longPressTimeout + const Duration(milliseconds: 150), () {
      _isScrolling = false;
    });
  }

  void _stopScrollMonitoringTimer() => _scrollMonitoringTimer?.cancel();

  void _onLongPressUpdate() {
    if (!scrollController.hasClients) return;

    final dy = _localPosition.dy;

    final height = scrollController.position.viewportDimension;
    final top = dy < height / 2;

    final distanceToEdge = max(0, top ? dy - _scrollableInsets.top : height - dy - _scrollableInsets.bottom);
    final threshold = height * _scrollEdgeRatio;
    if (distanceToEdge < threshold) {
      _setScrollSpeed((top ? -1 : 1) * roundToPrecision((threshold - distanceToEdge) / threshold, decimals: 1));
    } else {
      _setScrollSpeed(0);
    }

    final toItem = _getItemAt(_localPosition);
    if (toItem != null) {
      _toggleSelectionToIndex(items.indexOf(toItem));
    }
  }

  void _setScrollSpeed(double speedFactor) {
    if (speedFactor == _scrollSpeedFactor) return;
    _scrollSpeedFactor = speedFactor;
    _selectionUpdateTimer?.cancel();

    final current = scrollController.offset;
    if (speedFactor == 0) {
      scrollController.jumpTo(current);
      return;
    }

    final target = speedFactor > 0 ? scrollController.position.maxScrollExtent : .0;
    if (target != current) {
      final distance = target - current;
      final millis = distance * 1000 / _scrollMaxPixelPerSecond / speedFactor;
      scrollController.animateTo(
        target,
        duration: Duration(milliseconds: millis.round()),
        curve: Curves.linear,
      );
      // use a timer to update the selection, because `onLongPressMoveUpdate`
      // is not called when the pointer stays still while the view is scrolling
      _selectionUpdateTimer = Timer.periodic(_scrollUpdateInterval, (_) => _onLongPressUpdate());
    }
  }

  T? _getItemAt(Offset localPosition) {
    // as of Flutter v1.22.5, `hitTest` on the `ScrollView` render object works fine when it is static,
    // but when it is scrolling (through controller animation), result is incomplete and children are missing,
    // so we use custom layout computation instead to find the item.
    final offset = Offset(0, scrollController.offset - appBarHeight) + localPosition;
    final sectionedListLayout = context.read<SectionedListLayout<T>>();
    return sectionedListLayout.getItemAt(context.isRtl ? Offset(scrollableWidth - offset.dx, offset.dy) : offset);
  }

  void _toggleSelectionToIndex(int toIndex) {
    if (toIndex == -1) return;

    Iterable<T> getRange(int start, int end) => start < end && 0 <= start && end <= items.length ? items.getRange(start, end) : {};
    final selection = context.read<Selection<T>>();
    void addRange(int start, int end) => selection.addToSelection(getRange(start, end));
    void removeRange(int start, int end) => selection.removeFromSelection(getRange(start, end));

    if (_selecting) {
      if (toIndex <= _fromIndex) {
        if (toIndex < _lastToIndex) {
          addRange(toIndex, min(_fromIndex, _lastToIndex));
          if (_fromIndex < _lastToIndex) {
            removeRange(_fromIndex + 1, _lastToIndex + 1);
          }
        } else if (_lastToIndex < toIndex) {
          removeRange(_lastToIndex, toIndex);
        }
      } else if (_fromIndex < toIndex) {
        if (_lastToIndex < toIndex) {
          addRange(max(_fromIndex, _lastToIndex), toIndex + 1);
          if (_lastToIndex < _fromIndex) {
            removeRange(_lastToIndex, _fromIndex);
          }
        } else if (toIndex < _lastToIndex) {
          removeRange(toIndex + 1, _lastToIndex + 1);
        }
      }
      _lastToIndex = toIndex;
    } else {
      removeRange(min(_fromIndex, toIndex), max(_fromIndex, toIndex) + 1);
    }
  }
}

class _ConditionalPanGestureRecognizer extends PanGestureRecognizer {
  final bool Function(PointerEvent event) allowPointer;

  _ConditionalPanGestureRecognizer({
    super.debugOwner,
    required this.allowPointer,
  });

  @override
  bool isPointerAllowed(PointerEvent event) {
    if (event.buttons != kPrimaryButton) return false;
    if (!allowPointer(event)) return false;
    return super.isPointerAllowed(event);
  }
}

class _MacosMarqueePainter extends CustomPainter {
  final Rect rect;
  final Color accent;

  const _MacosMarqueePainter({
    required this.rect,
    required this.accent,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(2));
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = accent.withValues(alpha: 0.14)
        ..style = PaintingStyle.fill,
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = accent.withValues(alpha: 0.85)
        ..strokeWidth = 1.0
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _MacosMarqueePainter oldDelegate) {
    return oldDelegate.rect != rect || oldDelegate.accent != accent;
  }
}
