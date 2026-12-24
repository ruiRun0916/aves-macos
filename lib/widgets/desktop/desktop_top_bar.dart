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
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

class DesktopTopBar extends StatefulWidget {
  final CollectionLens collection;
  final Future<void> Function() onFoldersChanged;
  final VoidCallback onRefresh;
  final bool showInspector;
  final VoidCallback? onToggleInspector;

  const DesktopTopBar({
    super.key,
    required this.collection,
    required this.onFoldersChanged,
    required this.onRefresh,
    this.showInspector = false,
    this.onToggleInspector,
  });

  @override
  State<DesktopTopBar> createState() => _DesktopTopBarState();
}

class _DesktopTopBarState extends State<DesktopTopBar> {
  final TextEditingController _searchController = TextEditingController();
  final GlobalKey _sortButtonKey = GlobalKey();
  QueryFilter? _activeSearchFilter;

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

  Future<void> _showSortMenu(BuildContext context, SortFactor currentSort) async {
    final box = _sortButtonKey.currentContext?.findRenderObject() as RenderBox?;
    final pos = box != null ? box.localToGlobal(Offset(0, box.size.height + 4)) : const Offset(400, 50);

    final chosen = await showMacosContextMenu<SortFactor>(
      context: context,
      position: pos,
      minWidth: 165,
      items: [
        MacosMenuItem(value: SortFactor.date, label: '按日期', checked: currentSort == SortFactor.date),
        MacosMenuItem(value: SortFactor.albumItemName, label: '按名称', checked: currentSort == SortFactor.albumItemName),
        MacosMenuItem(value: SortFactor.size, label: '按体积', checked: currentSort == SortFactor.size),
        MacosMenuItem(value: SortFactor.rating, label: '按评分', checked: currentSort == SortFactor.rating),
        const MacosMenuDivider(),
        MacosMenuItem(value: SortFactor.random, label: '随机漫游', checked: currentSort == SortFactor.random),
      ],
    );
    if (chosen != null) {
      settings.setStoredCollectionSortFactor(widget.collection.filters, chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    final currentLayout = context.select<Settings, TileLayout>((s) => s.getTileLayout(CollectionPage.routeName));
    final currentSort = context.select<Settings, SortFactor>((s) => s.getStoredCollectionSortFactor(widget.collection.filters));
    final currentExtent = context.select<Settings, double>((s) => s.getTileExtent(CollectionPage.routeName));
    final brightness = context.select<Settings, AvesThemeBrightness>((s) => s.themeBrightness);

    final effectiveExtent = (currentExtent <= 0 ? 150.0 : currentExtent).clamp(72.0, 340.0);
    final filters = widget.collection.filters.where((f) => f is! QueryFilter || !f.live).toList();
    final selection = context.watch<Selection<AvesEntry>>();

    if (selection.isSelecting) {
      return _buildBatchEditBar(context, palette, selection);
    }

    final activeLayout = (currentLayout == TileLayout.mosaic || currentLayout == TileLayout.grid || currentLayout == TileLayout.list)
        ? currentLayout
        : TileLayout.mosaic;

    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: palette.toolbarBg,
        border: Border(bottom: BorderSide(color: palette.divider)),
      ),
      child: Row(
        children: [
          // Title & count
          Text(
            filters.isEmpty ? '全部图片' : filters.first.getLabel(context),
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: palette.primaryText,
            ),
          ),
          const SizedBox(width: 7),
          Text(
            '${widget.collection.entryCount}',
            style: TextStyle(
              fontSize: 12,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: palette.secondaryText,
            ),
          ),

          // Active filter pills
          if (filters.isNotEmpty) ...[
            const SizedBox(width: 10),
            Flexible(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: filters.map((filter) {
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Container(
                        height: 22,
                        padding: const EdgeInsets.only(left: 8, right: 4),
                        decoration: BoxDecoration(
                          color: palette.selectedBg,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              filter.getLabel(context),
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: palette.selectedFg,
                              ),
                            ),
                            const SizedBox(width: 3),
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => widget.collection.removeFilter(filter),
                              child: Icon(Icons.close_rounded, size: 13, color: palette.selectedFg),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
          ],

          const Spacer(),

          // Slim macOS Search Field
          SizedBox(
            width: 188,
            height: 28,
            child: TextField(
              controller: _searchController,
              onChanged: (v) {
                _applySearch(v);
                setState(() {});
              },
              style: TextStyle(fontSize: 12, color: palette.primaryText),
              decoration: InputDecoration(
                hintText: '搜索文件名或标签...',
                hintStyle: TextStyle(fontSize: 11.5, color: palette.secondaryText),
                prefixIcon: Icon(Icons.search_rounded, size: 14, color: palette.secondaryText),
                prefixIconConstraints: const BoxConstraints(minWidth: 28, maxWidth: 28),
                suffixIcon: _searchController.text.isNotEmpty
                    ? GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          _searchController.clear();
                          _applySearch('');
                          setState(() {});
                        },
                        child: Icon(Icons.close_rounded, size: 13, color: palette.secondaryText),
                      )
                    : null,
                suffixIconConstraints: const BoxConstraints(minWidth: 24, maxWidth: 24),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 6),
                filled: true,
                fillColor: palette.controlFill,
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(7),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(7),
                  borderSide: BorderSide(color: palette.accent, width: 1.5),
                ),
              ),
            ),
          ),

          const SizedBox(width: 10),

          // Apple Segmented Control (Mosaic / Grid / List)
          MacosSegmentedControl<TileLayout>(
            segments: const [
              MacosSegment(value: TileLayout.mosaic, icon: Icons.view_quilt_rounded, tooltip: '马赛克布局'),
              MacosSegment(value: TileLayout.grid, icon: Icons.grid_view_rounded, tooltip: '方格布局'),
              MacosSegment(value: TileLayout.list, icon: Icons.view_list_rounded, tooltip: '列表布局'),
            ],
            selected: activeLayout,
            onChanged: (layout) => settings.setTileLayout(CollectionPage.routeName, layout),
          ),

          const SizedBox(width: 8),

          // Thumbnail Size Slider
          Icon(Icons.photo_size_select_small_rounded, size: 12, color: palette.secondaryText),
          SizedBox(
            width: 82,
            child: Slider(
              min: 72,
              max: 320,
              value: effectiveExtent,
              onChanged: (v) => settings.setTileExtent(CollectionPage.routeName, v),
            ),
          ),
          Icon(Icons.photo_size_select_large_rounded, size: 14, color: palette.secondaryText),

          const SizedBox(width: 6),

          // Sort Button (opens frosted MacosContextMenu)
          KeyedSubtree(
            key: _sortButtonKey,
            child: MacosToolbarButton(
              icon: Icons.swap_vert_rounded,
              tooltip: '排序方式',
              onPressed: () => _showSortMenu(context, currentSort),
            ),
          ),

          // Light / Dark Mode Toggle
          MacosToolbarButton(
            icon: brightness == AvesThemeBrightness.light ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
            tooltip: brightness == AvesThemeBrightness.light ? '切换深色模式' : '切换浅色模式',
            onPressed: () {
              settings.themeBrightness = brightness == AvesThemeBrightness.light
                  ? AvesThemeBrightness.dark
                  : AvesThemeBrightness.light;
            },
          ),

          // Multi-select edit mode toggle
          MacosToolbarButton(
            icon: Icons.checklist_rounded,
            tooltip: '多选编辑（批量移动 / 复制 / 打标 / 旋转 / 删除）',
            onPressed: () => selection.select(),
          ),

          // Quick Create Album Button
          if (MacosFolderManager.instance.hasFolders)
            MacosToolbarButton(
              icon: Icons.create_new_folder_outlined,
              tooltip: '新建相册',
              onPressed: () => _showQuickCreateAlbumDialog(context),
            ),

          // Quick Choose Folder Button
          MacosToolbarButton(
            icon: Icons.folder_open_outlined,
            tooltip: '选择要访问的图片文件夹 (⌘O)',
            onPressed: () async {
              if (await MacosFolderManager.instance.chooseSingleFolder()) {
                await widget.onFoldersChanged();
              }
            },
          ),

          // Refresh Button
          MacosToolbarButton(
            icon: Icons.refresh_rounded,
            tooltip: '刷新图库 (⌘R)',
            onPressed: widget.onRefresh,
          ),

          if (widget.onToggleInspector != null) ...[
            const SizedBox(width: 2),
            MacosToolbarButton(
              icon: Icons.info_outline_rounded,
              tooltip: '显示 / 隐藏图片信息栏 (⌘I)',
              active: widget.showInspector,
              onPressed: widget.onToggleInspector,
            ),
          ],
        ],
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
        padding: const EdgeInsets.only(right: 2),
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
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: palette.isDark ? const Color(0xFF16283D) : const Color(0xFFEAF3FF),
        border: Border(bottom: BorderSide(color: palette.accent.withValues(alpha: 0.35))),
      ),
      child: Row(
        children: [
          Text(
            '已选 $count 项',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: palette.selectedFg,
            ),
          ),
          const SizedBox(width: 8),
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
          Container(
            width: 1,
            height: 18,
            margin: const EdgeInsets.symmetric(horizontal: 8),
            color: palette.divider,
          ),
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
              padding: const EdgeInsets.symmetric(horizontal: 14),
              minimumSize: const Size(0, 28),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
            ),
            onPressed: () {
              final sel = context.read<Selection<AvesEntry>>();
              sel.clearSelection();
              sel.browse();
            },
            child: const Text(
              '完成',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showQuickCreateAlbumDialog(BuildContext context) async {
    final folders = MacosFolderManager.instance.folders;
    if (folders.isEmpty) return;
    final parent = folders.first;
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('新建相册'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            hintText: '在 ${p.basename(parent)} 下新建文件夹',
            border: const OutlineInputBorder(),
          ),
          onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(controller.text.trim()), child: const Text('创建')),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty || !context.mounted) return;
    final newPath = p.join(parent, name);
    try {
      await Directory(newPath).create(recursive: true);
      if (context.mounted) {
        context.read<CollectionSource>().createStoredAlbum(newPath);
      }
    } catch (_) {}
  }
}
