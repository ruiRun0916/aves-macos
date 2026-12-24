import 'dart:ui';

import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/favourites.dart';
import 'package:aves/model/filters/covered/stored_album.dart';
import 'package:aves/model/filters/favourite.dart';
import 'package:aves/model/filters/mime.dart';
import 'package:aves/model/filters/recent.dart';
import 'package:aves/model/filters/trash.dart';
import 'package:aves/model/filters/type.dart';
import 'package:aves/model/selection.dart';
import 'package:aves/model/settings/settings.dart';
import 'package:aves/model/source/collection_lens.dart';
import 'package:aves/services/macos/macos_folder_manager.dart';
import 'package:aves/widgets/collection/collection_page.dart';
import 'package:aves/widgets/collection/entry_set_action_delegate.dart';
import 'package:aves/widgets/desktop/macos_ui.dart';
import 'package:aves_model/aves_model.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

/// Unified 58pt Apple macOS 26 Photos toolbar calibrated directly to native Photos proportions:
/// - 36pt circular glass Back/Forward buttons + crisp 15.5pt/12pt two-line title stack
/// - 38pt floating glass capsules with generous 20–21pt icons:
///   Zoom Slider (animated on click/step, smooth live drag), Layout/Sort/More,
///   Contextual Photo Actions (Info / Favorite / Rotate / Move / Trash), and 38pt Search Pill
class DesktopTopBar extends StatefulWidget {
  final CollectionLens collection;
  final Future<void> Function() onFoldersChanged;
  final VoidCallback onRefresh;
  final VoidCallback onOpenSettings;
  final bool showInspector;
  final bool sidebarCollapsed;
  final bool canGoBack;
  final bool canGoForward;
  final VoidCallback? onGoBack;
  final VoidCallback? onGoForward;
  final VoidCallback? onToggleInspector;
  final VoidCallback? onZoomInStep;
  final VoidCallback? onZoomOutStep;
  final VoidCallback? onLayoutWillChange;
  final FocusNode? searchFocusNode;
  final TextEditingController? searchController;

  const DesktopTopBar({
    super.key,
    required this.collection,
    required this.onFoldersChanged,
    required this.onRefresh,
    required this.onOpenSettings,
    this.showInspector = false,
    this.sidebarCollapsed = false,
    this.canGoBack = false,
    this.canGoForward = false,
    this.onGoBack,
    this.onGoForward,
    this.onToggleInspector,
    this.onZoomInStep,
    this.onZoomOutStep,
    this.onLayoutWillChange,
    this.searchFocusNode,
    this.searchController,
  });

  @override
  State<DesktopTopBar> createState() => _DesktopTopBarState();
}

class _DesktopTopBarState extends State<DesktopTopBar> {
  late final TextEditingController _ownSearchController = TextEditingController();
  late final FocusNode _ownSearchFocusNode = FocusNode();
  final GlobalKey _sortButtonKey = GlobalKey();
  final GlobalKey _moreButtonKey = GlobalKey();
  bool _searchFocused = false;

  TextEditingController get _searchController => widget.searchController ?? _ownSearchController;
  FocusNode get _searchFocusNode => widget.searchFocusNode ?? _ownSearchFocusNode;

  @override
  void initState() {
    super.initState();
    _searchFocusNode.addListener(_onFocusChange);
  }

  @override
  void dispose() {
    _searchFocusNode.removeListener(_onFocusChange);
    _ownSearchController.dispose();
    _ownSearchFocusNode.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    if (mounted) setState(() => _searchFocused = _searchFocusNode.hasFocus);
  }

  void _applySearch(String text) {
    widget.collection.setLiveQuery(text.trim());
  }

  String _resolveTitle(BuildContext context) {
    if (widget.collection.filters.contains(TrashFilter.instance)) return '最近删除';
    final visible = widget.collection.visibleFilters;
    if (visible.isEmpty) return '图库';
    final first = visible.first;
    if (first is FavouriteFilter) return '个人收藏';
    if (first is RecentlyAddedFilter) return '最近保存';
    if (first is MimeFilter && first == MimeFilter.video) return '视频';
    if (first is TypeFilter && first == TypeFilter.animated) return '动图';
    if (first is StoredAlbumFilter) return p.basename(first.album);
    return first.getLabel(context);
  }

  Future<void> _showSortMenu(BuildContext context) async {
    final box = _sortButtonKey.currentContext?.findRenderObject() as RenderBox?;
    final pos = box != null ? box.localToGlobal(Offset(0, box.size.height + 6)) : const Offset(500, 64);

    final filters = widget.collection.visibleFilters;
    final currentSort = settings.getEffectiveCollectionSortFactor(filters);
    final currentReverse = settings.getEffectiveCollectionSortReverse(filters);
    final currentSection = settings.getEffectiveCollectionSectionFactor(filters);

    final chosen = await showMacosContextMenu<String>(
      context: context,
      position: pos,
      minWidth: 214,
      items: [
        const MacosMenuHeader('排序方式'),
        MacosMenuItem(value: 'sort:${SortFactor.date.name}', label: '按日期', checked: currentSort == SortFactor.date),
        MacosMenuItem(value: 'sort:${SortFactor.albumItemName.name}', label: '按文件名', checked: currentSort == SortFactor.albumItemName),
        MacosMenuItem(value: 'sort:${SortFactor.size.name}', label: '按文件大小', checked: currentSort == SortFactor.size),
        MacosMenuItem(value: 'sort:${SortFactor.rating.name}', label: '按评分', checked: currentSort == SortFactor.rating),
        MacosMenuItem(value: 'sort:${SortFactor.random.name}', label: '随机漫游', checked: currentSort == SortFactor.random),
        const MacosMenuDivider(),
        MacosMenuItem(
          value: 'reverse',
          label: currentReverse ? '正序排列（旧→新 / A→Z）' : '倒序排列（新→旧 / Z→A）',
          icon: Icons.swap_vert_rounded,
        ),
        if (currentSort == SortFactor.date) ...[
          const MacosMenuDivider(),
          const MacosMenuHeader('分组显示'),
          MacosMenuItem(value: 'sec:${EntrySectionFactor.month.name}', label: '按月分组', checked: currentSection == EntrySectionFactor.month),
          MacosMenuItem(value: 'sec:${EntrySectionFactor.day.name}', label: '按日分组', checked: currentSection == EntrySectionFactor.day),
          MacosMenuItem(value: 'sec:${EntrySectionFactor.album.name}', label: '按相簿分组', checked: currentSection == EntrySectionFactor.album),
          MacosMenuItem(value: 'sec:${EntrySectionFactor.none.name}', label: '不分组（紧凑平铺）', checked: currentSection == EntrySectionFactor.none),
        ],
      ],
    );
    if (chosen == null || !context.mounted) return;
    if (chosen.startsWith('sort:')) {
      final factor = SortFactor.values.firstWhere((v) => v.name == chosen.substring(5));
      settings.setStoredCollectionSortFactor(widget.collection.filters, factor);
    } else if (chosen == 'reverse') {
      settings.setStoredCollectionSortReverse(widget.collection.filters, !currentReverse);
    } else if (chosen.startsWith('sec:')) {
      final sec = EntrySectionFactor.values.firstWhere((v) => v.name == chosen.substring(4));
      settings.setStoredCollectionSectionFactor(widget.collection.filters, sec);
    }
  }

  Future<void> _showMoreMenu(BuildContext context) async {
    final box = _moreButtonKey.currentContext?.findRenderObject() as RenderBox?;
    final pos = box != null ? box.localToGlobal(Offset(0, box.size.height + 6)) : const Offset(560, 64);
    final selection = context.read<Selection<AvesEntry>>();

    final chosen = await showMacosContextMenu<String>(
      context: context,
      position: pos,
      minWidth: 222,
      items: [
        const MacosMenuItem(value: 'select_all', label: '全选当前照片', icon: Icons.select_all_rounded, shortcut: '⌘A'),
        if (selection.selectedItemCount > 0)
          const MacosMenuItem(value: 'clear_sel', label: '取消选择', icon: Icons.deselect_rounded, shortcut: 'Esc'),
        const MacosMenuDivider(),
        const MacosMenuItem(value: 'folder', label: '选择图片文件夹...', icon: Icons.folder_open_outlined, shortcut: '⌘O'),
        const MacosMenuItem(value: 'refresh', label: '重新扫描图库', icon: Icons.refresh_rounded, shortcut: '⌘R'),
        const MacosMenuDivider(),
        MacosMenuItem(
          value: 'theme',
          label: settings.themeBrightness == AvesThemeBrightness.light ? '切换到深色外观' : '切换到浅色外观',
          icon: Icons.brightness_6_outlined,
        ),
        const MacosMenuItem(value: 'settings', label: '偏好设置...', icon: Icons.settings_outlined, shortcut: '⌘,'),
      ],
    );
    if (chosen == null || !context.mounted) return;
    switch (chosen) {
      case 'select_all':
        selection.setSelection(widget.collection.sortedEntries);
      case 'clear_sel':
        selection.browse();
      case 'folder':
        if (await MacosFolderManager.instance.chooseSingleFolder()) {
          await widget.onFoldersChanged();
        }
      case 'refresh':
        widget.onRefresh();
      case 'theme':
        settings.themeBrightness = settings.themeBrightness == AvesThemeBrightness.light
            ? AvesThemeBrightness.dark
            : AvesThemeBrightness.light;
      case 'settings':
        widget.onOpenSettings();
    }
  }

  Future<void> _toggleSelectedFavourite(BuildContext context, Set<AvesEntry> selected) async {
    if (selected.isEmpty) return;
    final allFav = selected.every(favourites.isFavourite);
    if (allFav) {
      await favourites.removeEntries(selected);
      if (context.mounted) showMacosToast(context, '已取消收藏 ${selected.length} 张照片', icon: Icons.favorite_border_rounded);
    } else {
      await favourites.add(selected);
      if (context.mounted) showMacosToast(context, '已收藏 ${selected.length} 张照片', icon: Icons.favorite_rounded);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    final currentLayout = context.select<Settings, TileLayout>((s) => s.getTileLayout(CollectionPage.routeName));
    final currentExtent = context.select<Settings, double>((s) => s.getTileExtent(CollectionPage.routeName));
    final effectiveExtent = (currentExtent <= 0 ? 150.0 : currentExtent).clamp(64.0, 300.0);
    final activeLayout = (currentLayout == TileLayout.mosaic || currentLayout == TileLayout.grid || currentLayout == TileLayout.list)
        ? currentLayout
        : TileLayout.mosaic;

    final selection = context.watch<Selection<AvesEntry>>();
    final selectedItems = selection.selectedItems;
    final hasSelection = selectedItems.isNotEmpty;
    final delegate = EntrySetActionDelegate();

    return ListenableBuilder(
      listenable: Listenable.merge([widget.collection, favourites]),
      builder: (context, _) {
        final title = _resolveTitle(context);
        final count = widget.collection.entryCount;
        final subtitle = hasSelection
            ? '已选 ${selectedItems.length} 张 · 共 $count 张'
            : '$count 张照片';
        final allFav = hasSelection && selectedItems.every(favourites.isFavourite);

        return AnimatedPadding(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.only(left: widget.sidebarCollapsed ? 130 : 16, right: 16),
          child: Container(
            height: 58,
            decoration: BoxDecoration(
              color: palette.canvasBg,
              border: Border(bottom: BorderSide(color: palette.divider, width: 0.6)),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxWidth < 940;
                final ultraCompact = constraints.maxWidth < 730;
                return Row(
                  children: [
                    // ---- Back / Forward history circles (36pt matching native macOS 26 Photos) ----
                    if (widget.canGoBack || widget.canGoForward) ...[
                      MacosGlassCircleButton(
                        icon: Icons.chevron_left_rounded,
                        tooltip: '返回 (⌘[)',
                        size: 36,
                        iconSize: 23,
                        onPressed: widget.canGoBack ? widget.onGoBack : null,
                      ),
                      if (widget.canGoForward) ...[
                        const SizedBox(width: 6),
                        MacosGlassCircleButton(
                          icon: Icons.chevron_right_rounded,
                          tooltip: '前进 (⌘])',
                          size: 36,
                          iconSize: 23,
                          onPressed: widget.onGoForward,
                        ),
                      ],
                      const SizedBox(width: 12),
                    ],

                    // ---- Two-line Apple Photos title stack (draggable window titlebar area) ----
                    Expanded(
                      child: MacosWindowDragArea(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w600,
                                  color: palette.primaryText,
                                  height: 1.18,
                                  letterSpacing: -0.15,
                                ),
                              ),
                              const SizedBox(height: 1.5),
                              Text(
                                subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w400,
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                  color: hasSelection ? palette.accent : palette.secondaryText,
                                  height: 1.15,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(width: 10),

                    // ---- Zoom Slider Capsule (38pt height matching native Photos) ----
                    if (!ultraCompact) ...[
                      MacosGlassCapsule(
                        height: 38,
                        children: [
                          _CapsuleIconBtn(
                            icon: Icons.photo_size_select_small_rounded,
                            tooltip: '缩小缩略图 (⌘-)',
                            width: 34,
                            iconSize: 18.5,
                            iconColor: palette.secondaryText,
                            onTap: widget.onZoomOutStep ??
                                () => settings.setTileExtent(
                                      CollectionPage.routeName,
                                      (effectiveExtent - 32).clamp(64.0, 300.0),
                                    ),
                          ),
                          SizedBox(
                            width: compact ? 84 : 124,
                            height: 38,
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 3.5,
                                activeTrackColor: palette.accent,
                                inactiveTrackColor: palette.controlFill,
                                thumbColor: Colors.white,
                                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7.5, elevation: 1.8),
                                overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                                overlayColor: palette.accent.withValues(alpha: 0.14),
                              ),
                              child: Slider(
                                min: 64,
                                max: 300,
                                value: effectiveExtent,
                                onChanged: (v) => settings.setTileExtent(CollectionPage.routeName, v),
                              ),
                            ),
                          ),
                          _CapsuleIconBtn(
                            icon: Icons.photo_size_select_large_rounded,
                            tooltip: '放大缩略图 (⌘+)',
                            width: 34,
                            iconSize: 19.5,
                            iconColor: palette.secondaryText,
                            onTap: widget.onZoomInStep ??
                                () => settings.setTileExtent(
                                      CollectionPage.routeName,
                                      (effectiveExtent + 32).clamp(64.0, 300.0),
                                    ),
                          ),
                        ],
                      ),
                      const SizedBox(width: 9),
                    ],

                    // ---- Layout + Sort + More Capsule (38pt height, 20pt icons) ----
                    MacosGlassCapsule(
                      height: 38,
                      children: [
                        _CapsuleSegBtn(
                          icon: Icons.view_quilt_outlined,
                          tooltip: '瀑布流（保持原比例）',
                          selected: activeLayout == TileLayout.mosaic,
                          onTap: () {
                            if (activeLayout != TileLayout.mosaic) {
                              widget.onLayoutWillChange?.call();
                              settings.setTileLayout(CollectionPage.routeName, TileLayout.mosaic);
                            }
                          },
                        ),
                        _CapsuleSegBtn(
                          icon: Icons.grid_view_rounded,
                          tooltip: '方格布局',
                          selected: activeLayout == TileLayout.grid,
                          onTap: () {
                            if (activeLayout != TileLayout.grid) {
                              widget.onLayoutWillChange?.call();
                              settings.setTileLayout(CollectionPage.routeName, TileLayout.grid);
                            }
                          },
                        ),
                        _CapsuleSegBtn(
                          icon: Icons.view_list_outlined,
                          tooltip: '列表布局',
                          selected: activeLayout == TileLayout.list,
                          onTap: () {
                            if (activeLayout != TileLayout.list) {
                              widget.onLayoutWillChange?.call();
                              settings.setTileLayout(CollectionPage.routeName, TileLayout.list);
                            }
                          },
                        ),
                        const MacosCapsuleDivider(),
                        _CapsuleIconBtn(
                          globalKey: _sortButtonKey,
                          icon: Icons.sort_rounded,
                          tooltip: '排序与分组',
                          width: 38,
                          iconSize: 21,
                          onTap: () => _showSortMenu(context),
                        ),
                        _CapsuleIconBtn(
                          globalKey: _moreButtonKey,
                          icon: Icons.more_horiz_rounded,
                          tooltip: '更多操作',
                          width: 38,
                          iconSize: 21,
                          onTap: () => _showMoreMenu(context),
                        ),
                      ],
                    ),

                    const SizedBox(width: 9),

                    // ---- Contextual Photo Actions Capsule (38pt height, 20.5pt icons) ----
                    MacosGlassCapsule(
                      height: 38,
                      children: [
                        _CapsuleIconBtn(
                          icon: Icons.info_outline_rounded,
                          tooltip: '照片信息 (⌘I)',
                          width: 38,
                          iconSize: 20.5,
                          active: widget.showInspector,
                          iconColor: widget.showInspector ? Colors.white : palette.accent,
                          onTap: widget.onToggleInspector,
                        ),
                        _CapsuleIconBtn(
                          icon: allFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                          tooltip: allFav ? '取消收藏 (F)' : '收藏 (F)',
                          width: 38,
                          iconSize: 20.5,
                          iconColor: hasSelection ? (allFav ? const Color(0xFFFF3B30) : palette.primaryText) : null,
                          onTap: hasSelection ? () => _toggleSelectedFavourite(context, selectedItems) : null,
                        ),
                        if (!compact)
                          _CapsuleIconBtn(
                            icon: Icons.rotate_right_rounded,
                            tooltip: '顺时针旋转 90° (R)',
                            width: 38,
                            iconSize: 20.5,
                            onTap: hasSelection ? () => delegate.onActionSelected(context, EntrySetAction.rotateCW) : null,
                          ),
                        if (!compact)
                          _CapsuleIconBtn(
                            icon: Icons.drive_file_move_outlined,
                            tooltip: '移动到相簿',
                            width: 38,
                            iconSize: 20.5,
                            onTap: hasSelection ? () => delegate.onActionSelected(context, EntrySetAction.move) : null,
                          ),
                        _CapsuleIconBtn(
                          icon: Icons.delete_outline_rounded,
                          tooltip: '移到废纸篓 (⌘⌫)',
                          width: 38,
                          iconSize: 20.5,
                          destructive: true,
                          onTap: hasSelection ? () => delegate.onActionSelected(context, EntrySetAction.delete) : null,
                        ),
                      ],
                    ),

                    const SizedBox(width: 9),

                    // ---- Search Pill (38pt height matching native macOS 26 Photos) ----
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOutCubic,
                      width: _searchFocused || _searchController.text.isNotEmpty
                          ? (compact ? 148 : 210)
                          : (compact ? 106 : 150),
                      height: 38,
                      decoration: BoxDecoration(
                        color: _searchFocused ? palette.glassBg : palette.controlFill.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(19),
                        border: Border.all(
                          color: _searchFocused ? palette.accent.withValues(alpha: 0.65) : palette.glassBorder,
                          width: _searchFocused ? 1.4 : 0.85,
                        ),
                      ),
                      child: Row(
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(left: 12, right: 6),
                            child: Icon(Icons.search_rounded, size: 18.5, color: palette.secondaryText),
                          ),
                          Expanded(
                            child: Focus(
                              onKeyEvent: (_, event) {
                                if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.escape) {
                                  if (_searchController.text.isNotEmpty) {
                                    _searchController.clear();
                                    _applySearch('');
                                  }
                                  _searchFocusNode.unfocus();
                                  return KeyEventResult.handled;
                                }
                                return KeyEventResult.ignored;
                              },
                              child: TextField(
                                controller: _searchController,
                                focusNode: _searchFocusNode,
                                onChanged: (v) {
                                  _applySearch(v);
                                  setState(() {});
                                },
                                style: TextStyle(fontSize: 14.5, color: palette.primaryText),
                                decoration: InputDecoration(
                                  hintText: '搜索',
                                  hintStyle: TextStyle(fontSize: 14.5, color: palette.secondaryText),
                                  border: InputBorder.none,
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(vertical: 8),
                                ),
                              ),
                            ),
                          ),
                          if (_searchController.text.isNotEmpty)
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () {
                                _searchController.clear();
                                _applySearch('');
                                setState(() {});
                              },
                              child: Padding(
                                padding: const EdgeInsets.only(right: 10, left: 4),
                                child: Icon(Icons.cancel_rounded, size: 16.5, color: palette.secondaryText),
                              ),
                            )
                          else
                            const SizedBox(width: 10),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }
}

/// Sleek frosted floating multi-select pill at the bottom center of the gallery,
/// appearing ONLY when 2 or more photos are selected.
class DesktopMultiSelectBar extends StatelessWidget {
  final CollectionLens collection;

  const DesktopMultiSelectBar({super.key, required this.collection});

  @override
  Widget build(BuildContext context) {
    final selection = context.watch<Selection<AvesEntry>>();
    final count = selection.selectedItemCount;
    final visible = count >= 2;
    final palette = MacosPalette.of(context);
    final delegate = EntrySetActionDelegate();

    return AnimatedSlide(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      offset: visible ? Offset.zero : const Offset(0, 1.5),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 160),
        opacity: visible ? 1.0 : 0.0,
        child: IgnorePointer(
          ignoring: !visible,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
              child: Container(
                height: 48,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: palette.popoverBg,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: palette.popoverBorder, width: 0.85),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: palette.isDark ? 0.45 : 0.16),
                      blurRadius: 22,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: palette.accent,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Text(
                        '已选 $count 项',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    MacosToolbarButton(
                      icon: Icons.drive_file_move_outlined,
                      label: '移动',
                      onPressed: () => delegate.onActionSelected(context, EntrySetAction.move),
                    ),
                    MacosToolbarButton(
                      icon: Icons.copy_rounded,
                      label: '复制',
                      onPressed: () => delegate.onActionSelected(context, EntrySetAction.copy),
                    ),
                    MacosToolbarButton(
                      icon: Icons.label_outline_rounded,
                      label: '标签',
                      onPressed: () => delegate.onActionSelected(context, EntrySetAction.editTags),
                    ),
                    MacosToolbarButton(
                      icon: Icons.star_outline_rounded,
                      label: '评分',
                      onPressed: () => delegate.onActionSelected(context, EntrySetAction.editRating),
                    ),
                    MacosToolbarButton(
                      icon: Icons.rotate_right_rounded,
                      tooltip: '旋转 (R)',
                      onPressed: () => delegate.onActionSelected(context, EntrySetAction.rotateCW),
                    ),
                    MacosToolbarButton(
                      icon: Icons.favorite_border_rounded,
                      tooltip: '收藏 (F)',
                      onPressed: () => delegate.onActionSelected(context, EntrySetAction.toggleFavourite),
                    ),
                    MacosToolbarButton(
                      icon: Icons.delete_outline_rounded,
                      tooltip: '移到废纸篓 (⌘⌫)',
                      destructive: true,
                      onPressed: () => delegate.onActionSelected(context, EntrySetAction.delete),
                    ),
                    const SizedBox(width: 4),
                    const MacosCapsuleDivider(),
                    const SizedBox(width: 4),
                    MacosToolbarButton(
                      icon: Icons.close_rounded,
                      tooltip: '取消选择 (Esc)',
                      onPressed: selection.browse,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CapsuleIconBtn extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final double width;
  final double iconSize;
  final Color? iconColor;
  final bool active;
  final bool destructive;
  final GlobalKey? globalKey;

  const _CapsuleIconBtn({
    required this.icon,
    required this.tooltip,
    this.onTap,
    this.width = 38,
    this.iconSize = 20.5,
    this.iconColor,
    this.active = false,
    this.destructive = false,
    this.globalKey,
  });

  @override
  State<_CapsuleIconBtn> createState() => _CapsuleIconBtnState();
}

class _CapsuleIconBtnState extends State<_CapsuleIconBtn> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    final enabled = widget.onTap != null;
    final fg = !enabled
        ? palette.secondaryText.withValues(alpha: 0.32)
        : widget.active
            ? Colors.white
            : (widget.destructive && _hovered)
                ? palette.destructive
                : (widget.iconColor ?? palette.primaryText);

    final bg = widget.active
        ? palette.accent
        : (_hovered && enabled)
            ? palette.controlHover
            : Colors.transparent;

    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            key: widget.globalKey,
            duration: const Duration(milliseconds: 120),
            width: widget.active ? widget.width - 6 : widget.width,
            height: widget.active ? 30 : 38,
            margin: widget.active ? const EdgeInsets.symmetric(horizontal: 3, vertical: 4) : EdgeInsets.zero,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: widget.active ? BorderRadius.circular(15) : BorderRadius.zero,
            ),
            child: Icon(widget.icon, size: widget.iconSize, color: fg),
          ),
        ),
      ),
    );
  }
}

class _CapsuleSegBtn extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final bool selected;
  final VoidCallback onTap;

  const _CapsuleSegBtn({
    required this.icon,
    required this.tooltip,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_CapsuleSegBtn> createState() => _CapsuleSegBtnState();
}

class _CapsuleSegBtnState extends State<_CapsuleSegBtn> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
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
            duration: const Duration(milliseconds: 150),
            curve: Curves.easeOutCubic,
            width: 35,
            height: 29,
            margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 2.5),
            decoration: BoxDecoration(
              color: widget.selected
                  ? palette.controlFill
                  : _hovered
                      ? palette.controlHover
                      : Colors.transparent,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(
              widget.icon,
              size: 19.5,
              color: widget.selected ? palette.accent : palette.primaryText,
            ),
          ),
        ),
      ),
    );
  }
}
