import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:aves/model/entry/entry.dart';
import 'package:aves/widgets/common/thumbnail/image.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Native macOS window channel for dragging empty titlebar areas and double-click zoom,
/// without enabling `isMovableByWindowBackground` (which breaks photo drag-and-drop).
class MacosWindowChannel {
  static const _channel = MethodChannel('aves/macos_window');

  static Future<void> startDragging() async {
    if (!Platform.isMacOS) return;
    try {
      await _channel.invokeMethod<void>('startDragging');
    } catch (_) {}
  }

  static Future<void> toggleZoom() async {
    if (!Platform.isMacOS) return;
    try {
      await _channel.invokeMethod<void>('toggleZoom');
    } catch (_) {}
  }
}

/// Interactive empty titlebar region that drags the macOS window on pointer down
/// and maximizes/restores on double-click, modeled after `nbonamy/foto`'s `DragToMoveArea`.
class MacosWindowDragArea extends StatelessWidget {
  final Widget child;

  const MacosWindowDragArea({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanStart: (_) => MacosWindowChannel.startDragging(),
      onDoubleTap: MacosWindowChannel.toggleZoom,
      child: child,
    );
  }
}

/// Unified Apple macOS Photos design tokens (light, dark, and pure-black variants).
/// Proportions follow macOS HIG & `macos_ui`: 52pt titlebar, 32pt glass capsules,
/// 228pt sidebar, crisp neutral surfaces, and Apple Blue `#007AFF` / `#0A84FF` accent.
class MacosPalette {
  final bool isDark;
  final Color accent;
  final Color destructive;
  final Color canvasBg;
  final Color sidebarBg;
  final Color toolbarBg;
  final Color glassBg;
  final Color glassBorder;
  final Color controlFill;
  final Color controlHover;
  final Color selectedBg;
  final Color selectedFg;
  final Color sidebarSelectedBg;
  final Color divider;
  final Color primaryText;
  final Color secondaryText;
  final Color popoverBg;
  final Color popoverBorder;
  final Color segmentTrack;
  final Color segmentThumb;
  final Color cardBg;

  const MacosPalette({
    required this.isDark,
    required this.accent,
    required this.destructive,
    required this.canvasBg,
    required this.sidebarBg,
    required this.toolbarBg,
    required this.glassBg,
    required this.glassBorder,
    required this.controlFill,
    required this.controlHover,
    required this.selectedBg,
    required this.selectedFg,
    required this.sidebarSelectedBg,
    required this.divider,
    required this.primaryText,
    required this.secondaryText,
    required this.popoverBg,
    required this.popoverBorder,
    required this.segmentTrack,
    required this.segmentThumb,
    required this.cardBg,
  });

  factory MacosPalette.of(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final pureBlack = isDark && theme.colorScheme.surface == Colors.black;
    if (isDark) {
      return MacosPalette(
        isDark: true,
        accent: const Color(0xFF0A84FF),
        destructive: const Color(0xFFFF453A),
        canvasBg: pureBlack ? Colors.black : const Color(0xFF161618),
        sidebarBg: pureBlack ? const Color(0xFF111113) : const Color(0xFF1F1F23),
        toolbarBg: pureBlack ? const Color(0xE60A0A0C) : const Color(0xEB1A1A1E),
        glassBg: const Color(0xD92B2B30),
        glassBorder: const Color(0x26FFFFFF),
        controlFill: const Color(0xFF2C2C31),
        controlHover: const Color(0x16FFFFFF),
        selectedBg: const Color(0x2E0A84FF),
        selectedFg: const Color(0xFF409CFF),
        sidebarSelectedBg: const Color(0xFF3A3A3F),
        divider: const Color(0x1EFFFFFF),
        primaryText: const Color(0xFFF5F5F7),
        secondaryText: const Color(0xFF98989D),
        popoverBg: const Color(0xE828282D),
        popoverBorder: const Color(0x2BFFFFFF),
        segmentTrack: const Color(0xFF2A2A2F),
        segmentThumb: const Color(0xFF4A4A50),
        cardBg: const Color(0xFF242428),
      );
    }
    return const MacosPalette(
      isDark: false,
      accent: Color(0xFF007AFF),
      destructive: Color(0xFFFF3B30),
      canvasBg: Color(0xFFFFFFFF),
      sidebarBg: Color(0xFFF5F5F7),
      toolbarBg: Color(0xF0FFFFFF),
      glassBg: Color(0xECFFFFFF),
      glassBorder: Color(0x1C000000),
      controlFill: Color(0xFFEBEBF0),
      controlHover: Color(0x0D000000),
      selectedBg: Color(0x1E007AFF),
      selectedFg: Color(0xFF0066D6),
      sidebarSelectedBg: Color(0xFFE5E5EA),
      divider: Color(0x17000000),
      primaryText: Color(0xFF1D1D1F),
      secondaryText: Color(0xFF86868B),
      popoverBg: Color(0xEEFAFAFC),
      popoverBorder: Color(0x20000000),
      segmentTrack: Color(0xFFE9E9EE),
      segmentThumb: Color(0xFFFFFFFF),
      cardBg: Color(0xFFFFFFFF),
    );
  }
}

/// Frosted floating pill container matching macOS 26 Photos toolbar capsules.
class MacosGlassCapsule extends StatelessWidget {
  final List<Widget> children;
  final double height;
  final EdgeInsetsGeometry padding;

  const MacosGlassCapsule({
    super.key,
    required this.children,
    this.height = 32,
    this.padding = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    final radius = BorderRadius.circular(height / 2);
    return Container(
      height: height,
      padding: padding,
      decoration: BoxDecoration(
        color: palette.glassBg,
        borderRadius: radius,
        border: Border.all(color: palette.glassBorder, width: 0.75),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: palette.isDark ? 0.24 : 0.05),
            blurRadius: 8,
            offset: const Offset(0, 1.5),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(height / 2 - 0.5),
        child: Row(mainAxisSize: MainAxisSize.min, children: children),
      ),
    );
  }
}

/// Hairline vertical divider inside a [MacosGlassCapsule].
class MacosCapsuleDivider extends StatelessWidget {
  const MacosCapsuleDivider({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 0.75,
      height: 16,
      color: MacosPalette.of(context).divider,
    );
  }
}

/// Circular glass button for macOS Photos back/forward and sidebar toggle controls.
class MacosGlassCircleButton extends StatefulWidget {
  final IconData icon;
  final String? tooltip;
  final VoidCallback? onPressed;
  final double size;
  final double iconSize;
  final bool active;
  final Color? iconColor;

  const MacosGlassCircleButton({
    super.key,
    required this.icon,
    this.tooltip,
    this.onPressed,
    this.size = 30,
    this.iconSize = 17,
    this.active = false,
    this.iconColor,
  });

  @override
  State<MacosGlassCircleButton> createState() => _MacosGlassCircleButtonState();
}

class _MacosGlassCircleButtonState extends State<MacosGlassCircleButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    final enabled = widget.onPressed != null;

    final fg = !enabled
        ? palette.secondaryText.withValues(alpha: 0.35)
        : widget.active
            ? Colors.white
            : (widget.iconColor ?? palette.primaryText);

    final bg = widget.active
        ? palette.accent
        : (_hovered && enabled)
            ? (palette.isDark ? const Color(0xFF3A3A40) : Colors.white)
            : palette.glassBg;

    Widget child = AnimatedScale(
      scale: _pressed ? 0.92 : 1.0,
      duration: const Duration(milliseconds: 90),
      curve: Curves.easeOutCubic,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOutCubic,
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: bg,
          border: Border.all(
            color: widget.active
                ? palette.accent
                : (_hovered && enabled)
                    ? palette.accent.withValues(alpha: 0.35)
                    : palette.glassBorder,
            width: 0.8,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: palette.isDark ? 0.25 : 0.06),
              blurRadius: 6,
              offset: const Offset(0, 1.5),
            ),
          ],
        ),
        child: Icon(widget.icon, size: widget.iconSize, color: fg),
      ),
    );

    if (widget.tooltip != null) {
      child = Tooltip(message: widget.tooltip!, child: child);
    }

    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        onTap: widget.onPressed,
        child: child,
      ),
    );
  }
}

sealed class MacosMenuEntry<T> {
  const MacosMenuEntry();
}

class MacosMenuItem<T> extends MacosMenuEntry<T> {
  final T value;
  final String label;
  final String? subtitle;
  final IconData? icon;
  final String? shortcut;
  final bool destructive;
  final bool checked;
  final bool enabled;

  const MacosMenuItem({
    required this.value,
    required this.label,
    this.subtitle,
    this.icon,
    this.shortcut,
    this.destructive = false,
    this.checked = false,
    this.enabled = true,
  });
}

class MacosMenuDivider<T> extends MacosMenuEntry<T> {
  const MacosMenuDivider();
}

class MacosMenuHeader<T> extends MacosMenuEntry<T> {
  final String title;
  const MacosMenuHeader(this.title);
}

Future<T?> showMacosContextMenu<T>({
  required BuildContext context,
  required Offset position,
  required List<MacosMenuEntry<T>> items,
  double minWidth = 204,
}) {
  final palette = MacosPalette.of(context);
  return Navigator.of(context, rootNavigator: true).push<T>(
    PageRouteBuilder<T>(
      opaque: false,
      barrierDismissible: true,
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 95),
      reverseTransitionDuration: const Duration(milliseconds: 70),
      pageBuilder: (ctx, animation, _) {
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(ctx).pop(),
          },
          child: Focus(
            autofocus: true,
            child: Stack(
              children: [
                Positioned.fill(
                  child: Listener(
                    behavior: HitTestBehavior.translucent,
                    onPointerDown: (_) => Navigator.of(ctx).pop(),
                    child: const SizedBox.expand(),
                  ),
                ),
                CustomSingleChildLayout(
                  delegate: _MacosMenuLayoutDelegate(position: position),
                  child: FadeTransition(
                    opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
                    child: ScaleTransition(
                      scale: Tween<double>(begin: 0.96, end: 1.0).animate(
                        CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
                      ),
                      alignment: Alignment.topLeft,
                      child: Material(
                        color: Colors.transparent,
                        child: Container(
                          constraints: BoxConstraints(minWidth: minWidth, maxWidth: 276),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: palette.isDark ? 0.45 : 0.16),
                                blurRadius: 24,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: BackdropFilter(
                              filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                              child: Container(
                                padding: const EdgeInsets.all(5),
                                decoration: BoxDecoration(
                                  color: palette.popoverBg,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: palette.popoverBorder, width: 0.75),
                                ),
                                child: IntrinsicWidth(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: items.map((entry) {
                                      return switch (entry) {
                                        MacosMenuDivider<T>() => Container(
                                            height: 0.75,
                                            margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 9),
                                            color: palette.divider,
                                          ),
                                        MacosMenuHeader<T>(:final title) => Padding(
                                            padding: const EdgeInsets.fromLTRB(10, 4, 10, 3),
                                            child: Text(
                                              title,
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: palette.secondaryText,
                                              ),
                                            ),
                                          ),
                                        MacosMenuItem<T>() => _MacosMenuItemRow<T>(
                                            item: entry,
                                            palette: palette,
                                            onTap: () => Navigator.of(ctx).pop(entry.value),
                                          ),
                                      };
                                    }).toList(),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class _MacosMenuLayoutDelegate extends SingleChildLayoutDelegate {
  final Offset position;

  _MacosMenuLayoutDelegate({required this.position});

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    return BoxConstraints.loose(Size(constraints.maxWidth - 16, constraints.maxHeight - 16));
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    double dx = position.dx;
    double dy = position.dy;
    if (dx + childSize.width > size.width - 8) {
      dx = (position.dx - childSize.width).clamp(8.0, size.width - childSize.width - 8);
    }
    if (dy + childSize.height > size.height - 8) {
      dy = (position.dy - childSize.height).clamp(8.0, size.height - childSize.height - 8);
    }
    return Offset(dx.clamp(8.0, size.width - 8.0), dy.clamp(8.0, size.height - 8.0));
  }

  @override
  bool shouldRelayout(covariant _MacosMenuLayoutDelegate oldDelegate) => oldDelegate.position != position;
}

class _MacosMenuItemRow<T> extends StatefulWidget {
  final MacosMenuItem<T> item;
  final MacosPalette palette;
  final VoidCallback onTap;

  const _MacosMenuItemRow({
    required this.item,
    required this.palette,
    required this.onTap,
  });

  @override
  State<_MacosMenuItemRow<T>> createState() => _MacosMenuItemRowState<T>();
}

class _MacosMenuItemRowState<T> extends State<_MacosMenuItemRow<T>> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final palette = widget.palette;
    final enabled = item.enabled;
    final active = _hovered && enabled;

    final bgColor = active ? (item.destructive ? palette.destructive : palette.accent) : Colors.transparent;
    final fgColor = active
        ? Colors.white
        : !enabled
            ? palette.secondaryText.withValues(alpha: 0.45)
            : item.destructive
                ? palette.destructive
                : palette.primaryText;
    final shortcutColor = active ? Colors.white.withValues(alpha: 0.85) : palette.secondaryText;

    final hasSubtitle = item.subtitle != null && item.subtitle!.isNotEmpty;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? widget.onTap : null,
        child: Container(
          constraints: BoxConstraints(minHeight: hasSubtitle ? 44 : 27),
          padding: EdgeInsets.symmetric(horizontal: 9, vertical: hasSubtitle ? 5 : 3.5),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(5.5),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 18,
                child: item.checked
                    ? Icon(Icons.check_rounded, size: 15, color: fgColor)
                    : item.icon != null
                        ? Icon(item.icon, size: 14.5, color: fgColor)
                        : null,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: hasSubtitle ? FontWeight.w500 : FontWeight.w400,
                        color: fgColor,
                      ),
                    ),
                    if (hasSubtitle)
                      Text(
                        item.subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: active ? Colors.white.withValues(alpha: 0.82) : palette.secondaryText,
                        ),
                      ),
                  ],
                ),
              ),
              if (item.shortcut != null) ...[
                const SizedBox(width: 14),
                Text(
                  item.shortcut!,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: shortcutColor,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class MacosSegment<T> {
  final T value;
  final IconData? icon;
  final String? label;
  final String? tooltip;

  const MacosSegment({
    required this.value,
    this.icon,
    this.label,
    this.tooltip,
  });
}

class MacosSegmentedControl<T> extends StatelessWidget {
  final List<MacosSegment<T>> segments;
  final T selected;
  final ValueChanged<T> onChanged;

  const MacosSegmentedControl({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    return Container(
      height: 30,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: palette.segmentTrack,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: segments.map((seg) {
          final isSelected = seg.value == selected;
          return _MacosSegmentItem(
            segment: seg,
            selected: isSelected,
            palette: palette,
            onTap: () => onChanged(seg.value),
          );
        }).toList(),
      ),
    );
  }
}

class _MacosSegmentItem<T> extends StatefulWidget {
  final MacosSegment<T> segment;
  final bool selected;
  final MacosPalette palette;
  final VoidCallback onTap;

  const _MacosSegmentItem({
    required this.segment,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  @override
  State<_MacosSegmentItem<T>> createState() => _MacosSegmentItemState<T>();
}

class _MacosSegmentItemState<T> extends State<_MacosSegmentItem<T>> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final seg = widget.segment;
    final palette = widget.palette;
    final fgColor = widget.selected ? palette.primaryText : palette.secondaryText;

    Widget content = AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOutCubic,
      padding: EdgeInsets.symmetric(horizontal: seg.label != null ? 10 : 8),
      height: 26,
      decoration: BoxDecoration(
        color: widget.selected
            ? palette.segmentThumb
            : _hovered
                ? palette.controlHover
                : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        boxShadow: widget.selected
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: palette.isDark ? 0.32 : 0.10),
                  blurRadius: 3,
                  offset: const Offset(0, 1),
                ),
              ]
            : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (seg.icon != null) Icon(seg.icon, size: 15, color: fgColor),
          if (seg.icon != null && seg.label != null) const SizedBox(width: 5),
          if (seg.label != null)
            Text(
              seg.label!,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w500,
                color: fgColor,
              ),
            ),
        ],
      ),
    );

    if (seg.tooltip != null) {
      content = Tooltip(message: seg.tooltip!, child: content);
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: content,
      ),
    );
  }
}

class MacosToolbarButton extends StatefulWidget {
  final IconData icon;
  final String? label;
  final String? tooltip;
  final VoidCallback? onPressed;
  final bool active;
  final bool destructive;
  final double size;

  const MacosToolbarButton({
    super.key,
    required this.icon,
    this.label,
    this.tooltip,
    this.onPressed,
    this.active = false,
    this.destructive = false,
    this.size = 28,
  });

  @override
  State<MacosToolbarButton> createState() => _MacosToolbarButtonState();
}

class _MacosToolbarButtonState extends State<MacosToolbarButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    final enabled = widget.onPressed != null;

    final fgColor = !enabled
        ? palette.secondaryText.withValues(alpha: 0.38)
        : widget.destructive
            ? palette.destructive
            : widget.active
                ? palette.accent
                : palette.primaryText;

    final bgColor = widget.active
        ? palette.selectedBg
        : (_hovered && enabled)
            ? palette.controlHover
            : Colors.transparent;

    Widget child = AnimatedContainer(
      duration: const Duration(milliseconds: 90),
      height: widget.size,
      constraints: BoxConstraints(minWidth: widget.size),
      padding: EdgeInsets.symmetric(horizontal: widget.label != null ? 8 : 5),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(widget.icon, size: 16.5, color: fgColor),
          if (widget.label != null) ...[
            const SizedBox(width: 5),
            Text(
              widget.label!,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: fgColor,
              ),
            ),
          ],
        ],
      ),
    );

    if (widget.tooltip != null) {
      child = Tooltip(message: widget.tooltip!, child: child);
    }

    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        onTap: widget.onPressed,
        child: AnimatedScale(
          scale: _pressed ? 0.94 : 1.0,
          duration: const Duration(milliseconds: 80),
          curve: Curves.easeOut,
          child: child,
        ),
      ),
    );
  }
}

class MacosSplitResizer extends StatefulWidget {
  final VoidCallback? onDragStart;
  final ValueChanged<double> onDragDelta;
  final VoidCallback? onDragEnd;
  final VoidCallback? onReset;

  const MacosSplitResizer({
    super.key,
    this.onDragStart,
    required this.onDragDelta,
    this.onDragEnd,
    this.onReset,
  });

  @override
  State<MacosSplitResizer> createState() => _MacosSplitResizerState();
}

class _MacosSplitResizerState extends State<MacosSplitResizer> {
  bool _hovered = false;
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    final lineWidth = _dragging ? 2.5 : (_hovered ? 1.5 : 0.0);
    final lineColor = _dragging
        ? palette.accent.withValues(alpha: 0.85)
        : _hovered
            ? palette.accent.withValues(alpha: 0.45)
            : Colors.transparent;

    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: (_) {
          setState(() => _dragging = true);
          widget.onDragStart?.call();
        },
        onHorizontalDragUpdate: (details) => widget.onDragDelta(details.delta.dx),
        onHorizontalDragEnd: (_) {
          setState(() => _dragging = false);
          widget.onDragEnd?.call();
        },
        onHorizontalDragCancel: () => setState(() => _dragging = false),
        onDoubleTap: widget.onReset,
        child: Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 90),
            width: lineWidth,
            color: lineColor,
          ),
        ),
      ),
    );
  }
}

class _MacosDragPointerState extends MultiDragPointerState {
  _MacosDragPointerState(super.initialPosition, super.kind, super.gestureSettings);

  @override
  void checkForResolutionAfterMove() {
    assert(pendingDelta != null);
    if (pendingDelta!.distance > 6.0) {
      resolve(GestureDisposition.accepted);
    }
  }

  @override
  void accepted(GestureMultiDragStartCallback starter) {
    starter(initialPosition);
  }
}

class _MacosMultiDragGestureRecognizer extends MultiDragGestureRecognizer {
  _MacosMultiDragGestureRecognizer({
    super.debugOwner,
    super.allowedButtonsFilter,
  });

  @override
  bool isPointerAllowed(PointerDownEvent event) {
    if (HardwareKeyboard.instance.isShiftPressed) {
      return false;
    }
    return super.isPointerAllowed(event);
  }

  @override
  MultiDragPointerState createNewPointerState(PointerDownEvent event) {
    return _MacosDragPointerState(event.position, event.kind, gestureSettings);
  }

  @override
  String get debugDescription => 'macos_multidrag';
}

class MacosDraggable<T extends Object> extends Draggable<T> {
  const MacosDraggable({
    super.key,
    required super.child,
    required super.feedback,
    super.data,
    super.childWhenDragging,
    super.maxSimultaneousDrags,
    super.onDragStarted,
    super.onDragUpdate,
    super.onDraggableCanceled,
    super.onDragEnd,
    super.onDragCompleted,
    super.ignoringFeedbackSemantics,
    super.ignoringFeedbackPointer = true,
  }) : super(dragAnchorStrategy: pointerDragAnchorStrategy);

  @override
  MultiDragGestureRecognizer createRecognizer(GestureMultiDragStartCallback onStart) {
    return _MacosMultiDragGestureRecognizer(
      debugOwner: this,
      allowedButtonsFilter: (buttons) => buttons == kPrimaryButton,
    )..onStart = onStart;
  }
}

class MacosDragFeedback extends StatelessWidget {
  final List<AvesEntry> entries;

  const MacosDragFeedback({
    super.key,
    required this.entries,
  });

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return const SizedBox.shrink();
    final count = entries.length;
    final palette = MacosPalette.of(context);

    return Material(
      color: Colors.transparent,
      child: Transform.translate(
        offset: const Offset(-37, -37),
        child: SizedBox(
          width: 86,
          height: 86,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              if (count > 1)
                Transform.rotate(
                  angle: 0.08,
                  child: Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      color: palette.cardBg,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.7), width: 1.5),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.28),
                          blurRadius: 12,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                  ),
                ),
              Container(
                width: 74,
                height: 74,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.9), width: 1.5),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.32),
                      blurRadius: 14,
                      offset: const Offset(0, 7),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6.5),
                  child: ThumbnailImage(
                    entry: entries.first,
                    extent: 80,
                    devicePixelRatio: 2,
                    isMosaic: false,
                  ),
                ),
              ),
              if (count > 1)
                Positioned(
                  top: 0,
                  right: 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: palette.accent,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.white, width: 1.5),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.25),
                          blurRadius: 6,
                        ),
                      ],
                    ),
                    child: Text(
                      '$count',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

OverlayEntry? _activeToastEntry;
Timer? _activeToastTimer;

void showMacosToast(BuildContext context, String message, {IconData? icon}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  final palette = MacosPalette.of(context);

  _activeToastTimer?.cancel();
  if (_activeToastEntry?.mounted == true) {
    _activeToastEntry?.remove();
  }

  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (ctx) => Positioned(
      left: 0,
      right: 0,
      bottom: 26,
      child: IgnorePointer(
        child: Center(
          child: Material(
            color: Colors.transparent,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(
                    color: palette.popoverBg,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: palette.popoverBorder, width: 0.75),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: palette.isDark ? 0.42 : 0.15),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon != null) ...[
                        Icon(icon, size: 15, color: palette.accent),
                        const SizedBox(width: 7),
                      ],
                      Text(
                        message,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: palette.primaryText,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  _activeToastEntry = entry;
  overlay.insert(entry);
  _activeToastTimer = Timer(const Duration(milliseconds: 2100), () {
    if (entry.mounted) {
      entry.remove();
    }
    if (_activeToastEntry == entry) _activeToastEntry = null;
  });
}

/// Circular macOS 26 Photos-style sidebar toggle button sitting cleanly beside the traffic lights.
class MacosSidebarToggleButton extends StatelessWidget {
  final bool collapsed;
  final VoidCallback onPressed;

  const MacosSidebarToggleButton({
    super.key,
    required this.collapsed,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return MacosGlassCircleButton(
      icon: collapsed ? Icons.view_sidebar_outlined : Icons.view_sidebar_rounded,
      tooltip: collapsed ? '显示边栏 (⌘\\)' : '隐藏边栏 (⌘\\)',
      size: 30,
      iconSize: 16,
      onPressed: onPressed,
    );
  }
}
