import 'dart:ui';

import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/favourites.dart';
import 'package:aves/model/settings/settings.dart';
import 'package:aves/model/source/collection_lens.dart';
import 'package:aves/services/common/services.dart';
import 'package:aves/widgets/common/thumbnail/image.dart';
import 'package:aves/widgets/desktop/desktop_inspector.dart';
import 'package:aves/widgets/desktop/macos_ui.dart';
import 'package:aves/widgets/viewer/action/entry_action_delegate.dart';
import 'package:aves/widgets/viewer/controls/controller.dart';
import 'package:aves/widgets/viewer/controls/notifications.dart';
import 'package:aves_model/aves_model.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

/// Native Apple macOS 26 Photos viewer chrome:
/// - Unified 58pt translucent frosted top bar cleanly clearing traffic lights (left: 84pt)
/// - 36pt `< 返回` glass pill + index badge, centered 15pt/12pt title & metadata, 38pt glass action capsule (20.5pt icons)
/// - Subtle hover 44pt `<` / `>` edge navigation buttons for mouse browsing
/// - 60pt frosted floating bottom thumbnail filmstrip with auto-centering active thumb
/// - Integrated slide-in 300pt right-hand Inspector drawer (I / ⌘I)
class MacosViewerChrome extends StatefulWidget {
  final List<AvesEntry> entries;
  final int index;
  final AvesEntry entry;
  final CollectionLens? collection;
  final ViewerController? viewerController;
  final Animation<double> overlayAnimation;
  final bool showInspector;
  final VoidCallback onToggleInspector;
  final VoidCallback onClose;

  const MacosViewerChrome({
    super.key,
    required this.entries,
    required this.index,
    required this.entry,
    required this.collection,
    this.viewerController,
    required this.overlayAnimation,
    required this.showInspector,
    required this.onToggleInspector,
    required this.onClose,
  });

  @override
  State<MacosViewerChrome> createState() => _MacosViewerChromeState();
}

class _MacosViewerChromeState extends State<MacosViewerChrome> {
  final ScrollController _filmstripController = ScrollController();
  bool _hoverLeftEdge = false;
  bool _hoverRightEdge = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollFilmstripToCurrent(animate: false));
  }

  @override
  void didUpdateWidget(covariant MacosViewerChrome oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollFilmstripToCurrent(animate: true));
    }
  }

  @override
  void dispose() {
    _filmstripController.dispose();
    super.dispose();
  }

  void _scrollFilmstripToCurrent({required bool animate}) {
    if (!_filmstripController.hasClients || widget.entries.length <= 1) return;
    const itemPitch = 48.0;
    final viewport = _filmstripController.position.viewportDimension;
    final target = (widget.index * itemPitch - (viewport - itemPitch) / 2)
        .clamp(0.0, _filmstripController.position.maxScrollExtent);
    if (animate) {
      _filmstripController.animateTo(
        target,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
      );
    } else {
      _filmstripController.jumpTo(target);
    }
  }

  String _formatSize(int? bytes) {
    if (bytes == null || bytes <= 0) return '';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  String _formatDate(int? millis) {
    if (millis == null || millis <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(millis);
    String pad(int n) => n.toString().padLeft(2, '0');
    return '${d.year}年${d.month}月${d.day}日 ${pad(d.hour)}:${pad(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    final entry = widget.entry;
    final hasPrev = widget.index > 0;
    final hasNext = widget.index < widget.entries.length - 1;
    final showFilmstrip = widget.entries.length > 1 && context.select<Settings, bool>((s) => s.showOverlayThumbnailPreview);

    return Stack(
      children: [
        // ---- Unified 58pt Translucent Top Bar (synchronized 220ms slide with Inspector) ----
        AnimatedPositioned(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          top: 0,
          left: 0,
          right: widget.showInspector ? 300 : 0,
          child: FadeTransition(
            opacity: widget.overlayAnimation,
            child: SlideTransition(
              position: Tween<Offset>(begin: const Offset(0, -0.35), end: Offset.zero).animate(
                CurvedAnimation(parent: widget.overlayAnimation, curve: Curves.easeOutCubic),
              ),
              child: ListenableBuilder(
                listenable: Listenable.merge([favourites, entry.metadataChangeNotifier]),
                builder: (context, _) {
                  final isFav = favourites.isFavourite(entry);
                  final title = entry.bestTitle ?? (entry.path != null ? p.basename(entry.path!) : '未命名');
                  final dateStr = _formatDate(entry.bestDate?.millisecondsSinceEpoch);
                  final dimsStr = '${entry.displaySize.width.round()} × ${entry.displaySize.height.round()}';
                  final sizeStr = _formatSize(entry.sizeBytes);
                  final subtitle = [
                    if (dateStr.isNotEmpty) dateStr,
                    dimsStr,
                    if (sizeStr.isNotEmpty) sizeStr,
                  ].join(' · ');

                  return ClipRect(
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                      child: Container(
                        height: 58,
                        padding: const EdgeInsets.only(left: 84, right: 16),
                        decoration: BoxDecoration(
                          color: palette.toolbarBg,
                          border: Border(bottom: BorderSide(color: palette.divider, width: 0.6)),
                        ),
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final showZoomCapsule = widget.viewerController != null && constraints.maxWidth >= 680;
                            final compactActions = constraints.maxWidth < 540;
                            return Row(
                              children: [
                                // Back glass pill cleanly clearing traffic lights
                                _ViewerBackPill(onTap: widget.onClose),
                                if (widget.entries.length > 1 && !compactActions) ...[
                                  const SizedBox(width: 10),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: palette.controlFill.withValues(alpha: 0.72),
                                      borderRadius: BorderRadius.circular(11),
                                    ),
                                    child: Text(
                                      '${widget.index + 1} / ${widget.entries.length}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                        fontFeatures: const [FontFeature.tabularFigures()],
                                        color: palette.secondaryText,
                                      ),
                                    ),
                                  ),
                                ],

                                const SizedBox(width: 12),

                                // Centered title + metadata stack (also acts as native window drag bar)
                                Expanded(
                                  child: MacosWindowDragArea(
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      crossAxisAlignment: CrossAxisAlignment.center,
                                      children: [
                                        Text(
                                          title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600,
                                            color: palette.primaryText,
                                            height: 1.18,
                                          ),
                                        ),
                                        const SizedBox(height: 1.5),
                                        Text(
                                          subtitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontFeatures: const [FontFeature.tabularFigures()],
                                            color: palette.secondaryText,
                                            height: 1.15,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),

                                const SizedBox(width: 12),

                                // Right glass zoom + action capsules (38pt height, 20.5pt icons)
                                if (showZoomCapsule) ...[
                                  MacosGlassCapsule(
                                    height: 38,
                                    children: [
                                      _ViewerActionBtn(
                                        icon: Icons.zoom_out_rounded,
                                        tooltip: '缩小 (⌘-)',
                                        onTap: () => widget.viewerController!.triggerZoom(ViewerZoomAction.zoomOut),
                                      ),
                                      _ViewerActionBtn(
                                        icon: Icons.fit_screen_outlined,
                                        tooltip: '适应窗口 (⌘0)',
                                        onTap: () => widget.viewerController!.triggerZoom(ViewerZoomAction.resetFit),
                                      ),
                                      _ViewerActionBtn(
                                        icon: Icons.zoom_in_rounded,
                                        tooltip: '放大 (⌘+)',
                                        onTap: () => widget.viewerController!.triggerZoom(ViewerZoomAction.zoomIn),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(width: 8),
                                ],
                                MacosGlassCapsule(
                                  height: 38,
                                  children: [
                                    _ViewerActionBtn(
                                      icon: isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                                      tooltip: isFav ? '取消收藏 (F)' : '收藏 (F)',
                                      iconColor: isFav ? const Color(0xFFFF3B30) : palette.primaryText,
                                      onTap: () async {
                                        if (isFav) {
                                          await favourites.removeEntries({entry});
                                          if (context.mounted) showMacosToast(context, '已取消收藏', icon: Icons.favorite_border_rounded);
                                        } else {
                                          await favourites.add({entry});
                                          if (context.mounted) showMacosToast(context, '已添加到个人收藏', icon: Icons.favorite_rounded);
                                        }
                                      },
                                    ),
                                    if (!compactActions)
                                      _ViewerActionBtn(
                                        icon: Icons.rotate_right_rounded,
                                        tooltip: '顺时针旋转 90° (R)',
                                        onTap: () => EntryActionDelegate(entry, entry, widget.collection)
                                            .onActionSelected(context, EntryAction.rotateCW),
                                      ),
                                    if (!compactActions)
                                      _ViewerActionBtn(
                                        icon: Icons.drive_file_move_outlined,
                                        tooltip: '移动到相簿',
                                        onTap: () => EntryActionDelegate(entry, entry, widget.collection)
                                            .onActionSelected(context, EntryAction.move),
                                      ),
                                    _ViewerActionBtn(
                                      icon: Icons.info_outline_rounded,
                                      tooltip: '照片信息 (⌘I)',
                                      active: widget.showInspector,
                                      iconColor: widget.showInspector ? Colors.white : palette.accent,
                                      onTap: widget.onToggleInspector,
                                    ),
                                    const MacosCapsuleDivider(),
                                    if (!compactActions)
                                      _ViewerActionBtn(
                                        icon: Icons.folder_open_rounded,
                                        tooltip: '在访达中显示',
                                        onTap: () => appService.shareSingle(entry.uri, entry.mimeType),
                                      ),
                                    _ViewerActionBtn(
                                      icon: Icons.delete_outline_rounded,
                                      tooltip: '移到废纸篓 (⌘⌫)',
                                      destructive: true,
                                      onTap: () => EntryActionDelegate(entry, entry, widget.collection)
                                          .onActionSelected(context, EntryAction.delete),
                                    ),
                                  ],
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),

        // ---- Left hover edge previous arrow ----
        if (hasPrev)
          Positioned(
            left: 18,
            top: 86,
            bottom: 96,
            width: 72,
            child: MouseRegion(
              onEnter: (_) => setState(() => _hoverLeftEdge = true),
              onExit: (_) => setState(() => _hoverLeftEdge = false),
              child: Align(
                alignment: Alignment.centerLeft,
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 150),
                  opacity: _hoverLeftEdge ? 1.0 : 0.0,
                  child: MacosGlassCircleButton(
                    icon: Icons.chevron_left_rounded,
                    tooltip: '上一张 (←)',
                    size: 44,
                    iconSize: 28,
                    onPressed: () => ShowPreviousEntryNotification(animate: false).dispatch(context),
                  ),
                ),
              ),
            ),
          ),

        // ---- Right hover edge next arrow ----
        if (hasNext)
          AnimatedPositioned(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            right: widget.showInspector ? 318 : 18,
            top: 86,
            bottom: 96,
            width: 72,
            child: MouseRegion(
              onEnter: (_) => setState(() => _hoverRightEdge = true),
              onExit: (_) => setState(() => _hoverRightEdge = false),
              child: Align(
                alignment: Alignment.centerRight,
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 150),
                  opacity: _hoverRightEdge ? 1.0 : 0.0,
                  child: MacosGlassCircleButton(
                    icon: Icons.chevron_right_rounded,
                    tooltip: '下一张 (→)',
                    size: 44,
                    iconSize: 28,
                    onPressed: () => ShowNextEntryNotification(animate: false).dispatch(context),
                  ),
                ),
              ),
            ),
          ),

        // ---- Bottom Floating Thumbnail Filmstrip (60pt Apple Photos style) ----
        if (showFilmstrip)
          AnimatedPositioned(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            left: 24,
            right: widget.showInspector ? 324 : 24,
            bottom: 18,
            child: FadeTransition(
              opacity: widget.overlayAnimation,
              child: SlideTransition(
                position: Tween<Offset>(begin: const Offset(0, 0.4), end: Offset.zero).animate(
                  CurvedAnimation(parent: widget.overlayAnimation, curve: Curves.easeOutCubic),
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 780),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(15),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                        child: Container(
                          height: 60,
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                          decoration: BoxDecoration(
                            color: palette.popoverBg,
                            borderRadius: BorderRadius.circular(15),
                            border: Border.all(color: palette.popoverBorder, width: 0.8),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: palette.isDark ? 0.44 : 0.15),
                                blurRadius: 22,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: ListView.builder(
                            controller: _filmstripController,
                            scrollDirection: Axis.horizontal,
                            itemCount: widget.entries.length,
                            itemBuilder: (ctx, i) {
                              final item = widget.entries[i];
                              final isCurrent = i == widget.index;
                              return GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => ShowEntryNotification(index: i, animate: false).dispatch(context),
                                child: MouseRegion(
                                  cursor: SystemMouseCursors.click,
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 140),
                                    curve: Curves.easeOutCubic,
                                    width: isCurrent ? 48 : 42,
                                    margin: EdgeInsets.symmetric(horizontal: isCurrent ? 4.5 : 2),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(6),
                                      border: isCurrent
                                          ? Border.all(color: palette.accent, width: 2.4)
                                          : Border.all(color: Colors.transparent, width: 1),
                                    ),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(4),
                                      child: ThumbnailImage(
                                        entry: item,
                                        extent: 72,
                                        devicePixelRatio: 2,
                                        isMosaic: false,
                                        fit: BoxFit.cover,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),

        // ---- Slide-in 300pt Right Inspector Drawer ----
        Positioned(
          top: 0,
          right: 0,
          bottom: 0,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            width: widget.showInspector ? 300 : 0,
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.topRight,
                minWidth: 300,
                maxWidth: 300,
                child: Row(
                  children: [
                    Container(width: 0.75, color: palette.divider),
                    Expanded(
                      child: DesktopInspectorPanel(
                        entry: entry,
                        selectedEntries: {entry},
                        collection: widget.collection,
                        onClose: widget.onToggleInspector,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ViewerBackPill extends StatefulWidget {
  final VoidCallback onTap;

  const _ViewerBackPill({required this.onTap});

  @override
  State<_ViewerBackPill> createState() => _ViewerBackPillState();
}

class _ViewerBackPillState extends State<_ViewerBackPill> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    return Tooltip(
      message: '返回图库 (Esc / Space)',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            height: 36,
            padding: const EdgeInsets.only(left: 8, right: 13),
            decoration: BoxDecoration(
              color: _hovered
                  ? (palette.isDark ? const Color(0xFF3A3A40) : Colors.white)
                  : palette.glassBg,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: _hovered ? palette.accent.withValues(alpha: 0.4) : palette.glassBorder,
                width: 0.85,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: palette.isDark ? 0.28 : 0.07),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.chevron_left_rounded, size: 22, color: palette.primaryText),
                const SizedBox(width: 1),
                Text(
                  '返回',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: palette.primaryText),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ViewerActionBtn extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final Color? iconColor;
  final bool active;
  final bool destructive;

  const _ViewerActionBtn({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.iconColor,
    this.active = false,
    this.destructive = false,
  });

  @override
  State<_ViewerActionBtn> createState() => _ViewerActionBtnState();
}

class _ViewerActionBtnState extends State<_ViewerActionBtn> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    final fg = widget.active
        ? Colors.white
        : (widget.destructive && _hovered)
            ? palette.destructive
            : (widget.iconColor ?? palette.primaryText);
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: widget.active ? 32 : 38,
            height: widget.active ? 30 : 38,
            margin: widget.active ? const EdgeInsets.symmetric(horizontal: 3, vertical: 4) : EdgeInsets.zero,
            decoration: BoxDecoration(
              color: widget.active
                  ? palette.accent
                  : _hovered
                      ? palette.controlHover
                      : Colors.transparent,
              borderRadius: widget.active ? BorderRadius.circular(15) : BorderRadius.zero,
            ),
            child: Icon(widget.icon, size: 20.5, color: fg),
          ),
        ),
      ),
    );
  }
}
