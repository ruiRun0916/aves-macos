import 'dart:ui';

import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/entry/extensions/props.dart';
import 'package:aves/model/favourites.dart';
import 'package:aves/model/settings/settings.dart';
import 'package:aves/model/source/collection_lens.dart';
import 'package:aves/services/common/services.dart';
import 'package:aves/widgets/common/thumbnail/image.dart';
import 'package:aves/widgets/desktop/desktop_inspector.dart';
import 'package:aves/widgets/desktop/macos_ui.dart';
import 'package:aves/widgets/viewer/action/entry_action_delegate.dart';
import 'package:aves/widgets/viewer/controls/notifications.dart';
import 'package:aves_model/aves_model.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

/// Native Apple macOS Photos viewer chrome:
/// - Unified 52pt translucent frosted top bar cleanly clearing traffic lights (left: 84pt)
/// - `< 返回` glass button + index badge, centered 2-line title/metadata, right glass action capsule
/// - Subtle hover `<` / `>` edge navigation buttons for mouse browsing
/// - Sleek frosted bottom floating thumbnail filmstrip with auto-centering active thumb
/// - Integrated slide-in right-hand Inspector drawer (I / ⌘I)
class MacosViewerChrome extends StatefulWidget {
  final List<AvesEntry> entries;
  final int index;
  final AvesEntry entry;
  final CollectionLens? collection;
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
    const itemPitch = 44.0;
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
        // ---- Unified 52pt Translucent Top Bar ----
        Positioned(
          top: 0,
          left: 0,
          right: widget.showInspector ? 286 : 0,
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
                        height: 52,
                        padding: const EdgeInsets.only(left: 84, right: 14),
                        decoration: BoxDecoration(
                          color: palette.toolbarBg,
                          border: Border(bottom: BorderSide(color: palette.divider, width: 0.6)),
                        ),
                        child: Row(
                          children: [
                            // Back button cleanly clearing traffic lights
                            _ViewerBackPill(onTap: widget.onClose),
                            if (widget.entries.length > 1) ...[
                              const SizedBox(width: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: palette.controlFill.withValues(alpha: 0.7),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '${widget.index + 1} / ${widget.entries.length}',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                    color: palette.secondaryText,
                                  ),
                                ),
                              ),
                            ],

                            const SizedBox(width: 12),

                            // Centered title + metadata stack (also acts as native window drag bar!)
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
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                        color: palette.primaryText,
                                        height: 1.15,
                                      ),
                                    ),
                                    const SizedBox(height: 1.5),
                                    Text(
                                      subtitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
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

                            // Right glass action capsule
                            MacosGlassCapsule(
                              height: 32,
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
                                _ViewerActionBtn(
                                  icon: Icons.rotate_right_rounded,
                                  tooltip: '顺时针旋转 90° (R)',
                                  onTap: () => EntryActionDelegate(entry, entry, widget.collection)
                                      .onActionSelected(context, EntryAction.rotateCW),
                                ),
                                _ViewerActionBtn(
                                  icon: Icons.info_outline_rounded,
                                  tooltip: '照片信息 (I)',
                                  active: widget.showInspector,
                                  iconColor: widget.showInspector ? Colors.white : palette.accent,
                                  onTap: widget.onToggleInspector,
                                ),
                                const MacosCapsuleDivider(),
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
            left: 16,
            top: 80,
            bottom: 90,
            width: 68,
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
                    size: 40,
                    iconSize: 26,
                    onPressed: () => ShowPreviousEntryNotification(animate: false).dispatch(context),
                  ),
                ),
              ),
            ),
          ),

        // ---- Right hover edge next arrow ----
        if (hasNext)
          Positioned(
            right: widget.showInspector ? 302 : 16,
            top: 80,
            bottom: 90,
            width: 68,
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
                    size: 40,
                    iconSize: 26,
                    onPressed: () => ShowNextEntryNotification(animate: false).dispatch(context),
                  ),
                ),
              ),
            ),
          ),

        // ---- Bottom Floating Thumbnail Filmstrip (Apple Photos style) ----
        if (showFilmstrip)
          Positioned(
            left: 24,
            right: widget.showInspector ? 310 : 24,
            bottom: 16,
            child: FadeTransition(
              opacity: widget.overlayAnimation,
              child: SlideTransition(
                position: Tween<Offset>(begin: const Offset(0, 0.4), end: Offset.zero).animate(
                  CurvedAnimation(parent: widget.overlayAnimation, curve: Curves.easeOutCubic),
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 740),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                        child: Container(
                          height: 54,
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          decoration: BoxDecoration(
                            color: palette.popoverBg,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: palette.popoverBorder, width: 0.75),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: palette.isDark ? 0.42 : 0.14),
                                blurRadius: 20,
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
                                    width: isCurrent ? 44 : 38,
                                    margin: EdgeInsets.symmetric(horizontal: isCurrent ? 4 : 2),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(5.5),
                                      border: isCurrent
                                          ? Border.all(color: palette.accent, width: 2.2)
                                          : Border.all(color: Colors.transparent, width: 1),
                                    ),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(4),
                                      child: ThumbnailImage(
                                        entry: item,
                                        extent: 64,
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

        // ---- Slide-in Right Inspector Drawer ----
        Positioned(
          top: 0,
          right: 0,
          bottom: 0,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            width: widget.showInspector ? 286 : 0,
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.topRight,
                minWidth: 286,
                maxWidth: 286,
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
            height: 30,
            padding: const EdgeInsets.only(left: 7, right: 11),
            decoration: BoxDecoration(
              color: _hovered
                  ? (palette.isDark ? const Color(0xFF3A3A40) : Colors.white)
                  : palette.glassBg,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(
                color: _hovered ? palette.accent.withValues(alpha: 0.4) : palette.glassBorder,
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
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.chevron_left_rounded, size: 19, color: palette.primaryText),
                const SizedBox(width: 1),
                Text(
                  '返回',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: palette.primaryText),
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
            width: widget.active ? 30 : 34,
            height: widget.active ? 26 : 32,
            margin: widget.active ? const EdgeInsets.symmetric(horizontal: 2, vertical: 3) : EdgeInsets.zero,
            decoration: BoxDecoration(
              color: widget.active
                  ? palette.accent
                  : _hovered
                      ? palette.controlHover
                      : Colors.transparent,
              borderRadius: widget.active ? BorderRadius.circular(13) : BorderRadius.zero,
            ),
            child: Icon(widget.icon, size: 16.5, color: fg),
          ),
        ),
      ),
    );
  }
}
