import 'dart:io';

import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/filters/query.dart';
import 'package:aves/model/selection.dart';
import 'package:aves/model/settings/settings.dart';
import 'package:aves/model/source/collection_lens.dart';
import 'package:aves/model/source/collection_source.dart';
import 'package:aves/services/macos/macos_folder_manager.dart';
import 'package:aves/widgets/collection/collection_page.dart';
import 'package:aves/widgets/collection/entry_set_action_delegate.dart';
import 'package:aves/widgets/desktop/macos_ui.dart';
import 'package:aves_model/aves_model.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Toolbar modeled after Apple Photos on macOS:
/// - Enlarged 64pt bar with crisp capsule controls
/// - Smooth zoom slider (no + / - buttons) bound to animated tile extent
/// - Segmented layout capsule, more menu, blue info (ⓘ), refresh and rounded search capsule
class DesktopTopBar extends StatefulWidget {
  final CollectionLens collection;
  final Future<void> Function() onFoldersChanged;
  final VoidCallback onRefresh;
  final bool showInspector;
  final bool sidebarCollapsed;
  final VoidCallback? onToggleInspector;

  const DesktopTopBar({
    super.key,
    required this.collection,
    required this.onFoldersChanged,
    required this.onRefresh,
    this.showInspector = false,
    this.sidebarCollapsed = false,
    this.onToggleInspector,
  });

  @override
  State<DesktopTopBar> createState() => _DesktopTopBarState();
}

class _DesktopTopBarState extends State<DesktopTopBar> {
  final TextEditingController _searchController = TextEditingController();
  final GlobalKey _moreButtonKey = GlobalKey();
  QueryFilter? _activeSearchFilter;
  bool _searchExpanded = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _applySearch(String text) {
    final trimmed = text.trim();
    if (_activeSearchFilter != null) {
      widget.collection.removeFilter(_activeSearchFilter!);
      _activeSearchFilter = null;
    }
    if (trimmed.isNotEmpty) {
      final filter = QueryFilter(trimmed, settings.calendar, live: true);
      _activeSearchFilter = filter;
      widget.collection.addFilters({filter});
    }
  }

  Future<void> _showMoreMenu(BuildContext context, SortFactor currentSort) async {
    final box = _moreButtonKey.currentContext?.findRenderObject() as RenderBox?;
    final pos = box != null ? box.localToGlobal(Offset(0, box.size.height + 8)) : const Offset(500, 68);

    final chosen = await showMacosContextMenu<String>(
      context: context,
      position: pos,
      minWidth: 230,
      items: [
        const MacosMenuHeader('排序方式'),
        MacosMenuItem(value: 'sort:${SortFactor.date.name}', label: '按日期', checked: currentSort == SortFactor.date),
        MacosMenuItem(value: 'sort:${SortFactor.albumItemName.name}', label: '按名称', checked: currentSort == SortFactor.albumItemName),
        MacosMenuItem(value: 'sort:${SortFactor.size.name}', label: '按体积', checked: currentSort == SortFactor.size),
        MacosMenuItem(value: 'sort:${SortFactor.random.name}', label: '随机漫游', checked: currentSort == SortFactor.random),
        const MacosMenuDivider(),
        const MacosMenuItem(value: 'select', label: '多选照片...', icon: Icons.checklist_rounded),
        const MacosMenuItem(value: 'rotate', label: '切换浅色 / 深色模式', icon: Icons.brightness_6_outlined),
        const MacosMenuDivider(),
        const MacosMenuItem(value: 'refresh', label: '重新扫描图库', icon: Icons.refresh_rounded, shortcut: '⌘R'),
        const MacosMenuItem(value: 'folder', label: '选择图片文件夹...', icon: Icons.folder_open_outlined, shortcut: '⌘O'),
      ],
    );
    if (chosen == null || !context.mounted) return;
    if (chosen.startsWith('sort:')) {
      final name = chosen.substring(5);
      final factor = SortFactor.values.firstWhere((v) => v.name == name);
      settings.setStoredCollectionSortFactor(widget.collection.filters, factor);
    } else {
      switch (chosen) {
        case 'select':
          context.read<Selection<AvesEntry>>().select();
          break;
        case 'rotate':
          settings.themeBrightness = settings.themeBrightness == AvesThemeBrightness.light
              ? AvesThemeBrightness.dark
              : AvesThemeBrightness.light;
          break;
        case 'refresh':
          widget.onRefresh();
          break;
        case 'folder':
          if (await MacosFolderManager.instance.chooseSingleFolder()) {
            await widget.onFoldersChanged();
          }
          break;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    final currentLayout = context.select<Settings, TileLayout>((s) => s.getTileLayout(CollectionPage.routeName));
    final currentSort = context.select<Settings, SortFactor>((s) => s.getStoredCollectionSortFactor(widget.collection.filters));
    final currentExtent = context.select<Settings, double>((s) => s.getTileExtent(CollectionPage.routeName));

    final effectiveExtent = (currentExtent <= 0 ? 150.0 : currentExtent).clamp(72.0, 320.0);
    final filters = widget.collection.filters.where((f) => f is! QueryFilter || !f.live).toList();
    final selection = context.watch<Selection<AvesEntry>>();

    if (selection.isSelecting) {
      return _buildBatchEditBar(context, palette, selection);
    }

    final activeLayout = (currentLayout == TileLayout.mosaic || currentLayout == TileLayout.grid || currentLayout == TileLayout.list)
        ? currentLayout
        : TileLayout.mosaic;

    final captionText = filters.isEmpty ? null : filters.first.getLabel(context);

    return Container(
      height: 64,
      padding: EdgeInsets.only(left: widget.sidebarCollapsed ? 130 : 16, right: 16),
      decoration: BoxDecoration(
        color: palette.canvasBg,
        border: Border(bottom: BorderSide(color: palette.divider, width: 0.5)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 860;
          return Row(
            children: [
              if (captionText != null && !compact) ...[
                Flexible(
                  child: Text(
                    captionText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: palette.primaryText),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  '${widget.collection.entryCount}',
                  style: TextStyle(fontSize: 14, color: palette.secondaryText),
                ),
                const SizedBox(width: 12),
              ],

              if (filters.isNotEmpty)
                Flexible(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: filters.map((filter) {
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: Container(
                            height: 30,
                            padding: const EdgeInsets.only(left: 12, right: 6),
                            decoration: BoxDecoration(
                              color: palette.selectedBg,
                              borderRadius: BorderRadius.circular(15),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  filter.getLabel(context),
                                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: palette.selectedFg),
                                ),
                                const SizedBox(width: 4),
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => widget.collection.removeFilter(filter),
                                  child: Icon(Icons.close_rounded, size: 15, color: palette.selectedFg),
                                ),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ),

              const Spacer(),

              // ---- Zoom slider capsule (Apple Photos style) ----
              _CapsuleGroup(
                palette: palette,
                height: 40,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 12, right: 2),
                    child: Icon(Icons.photo_size_select_small_rounded, size: 17, color: palette.secondaryText),
                  ),
                  SizedBox(
                    width: compact ? 96 : 146,
                    height: 40,
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 4,
                        activeTrackColor: palette.accent,
                        inactiveTrackColor: palette.controlFill,
                        thumbColor: Colors.white,
                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8, elevation: 2),
                        overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
                        overlayColor: palette.accent.withValues(alpha: 0.14),
                      ),
                      child: Slider(
                        min: 72,
                        max: 320,
                        value: effectiveExtent,
                        onChanged: (v) => settings.setTileExtent(CollectionPage.routeName, v),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 2, right: 12),
                    child: Icon(Icons.photo_size_select_large_rounded, size: 19, color: palette.secondaryText),
                  ),
                ],
              ),

              const SizedBox(width: 10),

              // ---- Layout segmented capsule + More (...) ----
              _CapsuleGroup(
                palette: palette,
                height: 40,
                children: [
                  _CapsuleLayoutButton(
                    palette: palette,
                    icon: Icons.view_quilt_outlined,
                    tooltip: '瀑布流布局',
                    selected: activeLayout == TileLayout.mosaic,
                    onTap: () => settings.setTileLayout(CollectionPage.routeName, TileLayout.mosaic),
                  ),
                  _CapsuleLayoutButton(
                    palette: palette,
                    icon: Icons.grid_view_rounded,
                    tooltip: '方格布局',
                    selected: activeLayout == TileLayout.grid,
                    onTap: () => settings.setTileLayout(CollectionPage.routeName, TileLayout.grid),
                  ),
                  _CapsuleLayoutButton(
                    palette: palette,
                    icon: Icons.view_list_outlined,
                    tooltip: '列表布局',
                    selected: activeLayout == TileLayout.list,
                    onTap: () => settings.setTileLayout(CollectionPage.routeName, TileLayout.list),
                  ),
                  _CapsuleDivider(palette: palette),
                  _CapsuleIcon(
                    icon: Icons.more_horiz_rounded,
                    tooltip: '更多选项',
                    onTap: () => _showMoreMenu(context, currentSort),
                    globalKey: _moreButtonKey,
                  ),
                ],
              ),

              const SizedBox(width: 10),

              // ---- Info (ⓘ) + Refresh capsule ----
              _CapsuleGroup(
                palette: palette,
                height: 40,
                children: [
                  _CapsuleIcon(
                    icon: Icons.info_outline_rounded,
                    tooltip: '显示 / 隐藏照片信息 (⌘I)',
                    iconColor: palette.accent,
                    filledActive: widget.showInspector,
                    activeBg: palette.accent,
                    onTap: widget.onToggleInspector ?? () {},
                  ),
                  _CapsuleDivider(palette: palette),
                  _CapsuleIcon(
                    icon: Icons.refresh_rounded,
                    tooltip: '刷新图库 (⌘R)',
                    onTap: widget.onRefresh,
                  ),
                ],
              ),

              const SizedBox(width: 10),

              // ---- Search capsule ----
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                width: _searchExpanded || _searchController.text.isNotEmpty ? (compact ? 150 : 220) : (compact ? 100 : 150),
                height: 40,
                decoration: BoxDecoration(
                  color: palette.controlFill.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: _searchExpanded ? palette.accent.withValues(alpha: 0.6) : palette.divider,
                    width: _searchExpanded ? 1.5 : 0.9,
                  ),
                ),
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(left: 12, right: 6),
                      child: Icon(Icons.search_rounded, size: 18, color: palette.secondaryText),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        onTap: () {
                          if (!_searchExpanded) setState(() => _searchExpanded = true);
                        },
                        onChanged: (v) {
                          _applySearch(v);
                          setState(() {});
                        },
                        onSubmitted: (_) => setState(() => _searchExpanded = false),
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
                    if (_searchController.text.isNotEmpty)
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          _searchController.clear();
                          _applySearch('');
                          setState(() => _searchExpanded = false);
                        },
                        child: Padding(
                          padding: const EdgeInsets.only(right: 10, left: 4),
                          child: Icon(Icons.cancel_rounded, size: 16, color: palette.secondaryText),
                        ),
                      )
                    else
                      const SizedBox(width: 8),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildBatchEditBar(
    BuildContext context,
    MacosPalette palette,
    Selection<AvesEntry> selection,
  ) {
    final count = selection.selectedItemCount;
    final hasSelection = count > 0;
    final delegate = EntrySetActionDelegate();

    Widget actionBtn(IconData icon, String label, EntrySetAction action, {bool destructive = false}) {
      return Padding(
        padding: const EdgeInsets.only(right: 4),
        child: MacosToolbarButton(
          icon: icon,
          label: label,
          tooltip: label,
          destructive: destructive,
          onPressed: hasSelection ? () => delegate.onActionSelected(context, action) : null,
        ),
      );
    }

    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: palette.isDark ? const Color(0xFF16283D) : const Color(0xFFEAF3FF),
        border: Border(bottom: BorderSide(color: palette.accent.withValues(alpha: 0.35))),
      ),
      child: Row(
        children: [
          Text('已选 $count 项', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: palette.selectedFg)),
          const SizedBox(width: 10),
          MacosToolbarButton(
            icon: Icons.select_all_rounded,
            label: '全选',
            onPressed: () => selection.addToSelection(widget.collection.sortedEntries),
          ),
          MacosToolbarButton(
            icon: Icons.deselect_rounded,
            label: '清空',
            onPressed: selection.clearSelection,
          ),
          Container(width: 1, height: 22, margin: const EdgeInsets.symmetric(horizontal: 10), color: palette.divider),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  actionBtn(Icons.drive_file_move_outlined, '移动', EntrySetAction.move),
                  actionBtn(Icons.copy_rounded, '复制', EntrySetAction.copy),
                  actionBtn(Icons.label_outline_rounded, '标签', EntrySetAction.editTags),
                  actionBtn(Icons.star_outline_rounded, '评分', EntrySetAction.editRating),
                  actionBtn(Icons.drive_file_rename_outline_rounded, '重命名', EntrySetAction.rename),
                  actionBtn(Icons.rotate_right_rounded, '旋转', EntrySetAction.rotateCW),
                  actionBtn(Icons.flip_rounded, '翻转', EntrySetAction.flip),
                  actionBtn(Icons.favorite_outline_rounded, '收藏', EntrySetAction.toggleFavourite),
                  actionBtn(Icons.delete_outline_rounded, '删除', EntrySetAction.delete, destructive: true),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: palette.accent,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              minimumSize: const Size(0, 34),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
            ),
            onPressed: () {
              final sel = context.read<Selection<AvesEntry>>();
              sel.clearSelection();
              sel.browse();
            },
            child: const Text('完成', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}

class _CapsuleGroup extends StatelessWidget {
  final MacosPalette palette;
  final double height;
  final List<Widget> children;

  const _CapsuleGroup({required this.palette, required this.height, required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: palette.canvasBg,
        borderRadius: BorderRadius.circular(height / 2),
        border: Border.all(color: palette.divider, width: 0.9),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(height / 2 - 1),
        child: Row(mainAxisSize: MainAxisSize.min, children: children),
      ),
    );
  }
}

class _CapsuleDivider extends StatelessWidget {
  final MacosPalette palette;
  const _CapsuleDivider({required this.palette});

  @override
  Widget build(BuildContext context) {
    return Container(width: 0.9, height: 20, color: palette.divider);
  }
}

class _CapsuleIcon extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final Color? iconColor;
  final bool filledActive;
  final Color? activeBg;
  final GlobalKey? globalKey;

  const _CapsuleIcon({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.iconColor,
    this.filledActive = false,
    this.activeBg,
    this.globalKey,
  });

  @override
  State<_CapsuleIcon> createState() => _CapsuleIconState();
}

class _CapsuleIconState extends State<_CapsuleIcon> {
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
            key: widget.globalKey,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            width: 42,
            height: 40,
            color: widget.filledActive
                ? (widget.activeBg ?? palette.accent)
                : _hovered
                    ? palette.controlHover
                    : Colors.transparent,
            child: Icon(
              widget.icon,
              size: 20,
              color: widget.filledActive ? Colors.white : (widget.iconColor ?? palette.primaryText),
            ),
          ),
        ),
      ),
    );
  }
}

class _CapsuleLayoutButton extends StatefulWidget {
  final MacosPalette palette;
  final IconData icon;
  final String tooltip;
  final bool selected;
  final VoidCallback onTap;

  const _CapsuleLayoutButton({
    required this.palette,
    required this.icon,
    required this.tooltip,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_CapsuleLayoutButton> createState() => _CapsuleLayoutButtonState();
}

class _CapsuleLayoutButtonState extends State<_CapsuleLayoutButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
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
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            width: 36,
            margin: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
            height: 30,
            decoration: BoxDecoration(
              color: widget.selected
                  ? palette.controlFill
                  : _hovered
                      ? palette.controlHover
                      : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(widget.icon, size: 18, color: widget.selected ? palette.accent : palette.primaryText),
          ),
        ),
      ),
    );
  }
}
