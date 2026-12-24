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
import 'package:aves_model/aves_model.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

class DesktopTopBar extends StatefulWidget {
  final CollectionLens collection;
  final Future<void> Function() onFoldersChanged;
  final VoidCallback onRefresh;

  const DesktopTopBar({
    super.key,
    required this.collection,
    required this.onFoldersChanged,
    required this.onRefresh,
  });

  @override
  State<DesktopTopBar> createState() => _DesktopTopBarState();
}

class _DesktopTopBarState extends State<DesktopTopBar> {
  final TextEditingController _searchController = TextEditingController();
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final currentLayout = context.select<Settings, TileLayout>((s) => s.getTileLayout(CollectionPage.routeName));
    final currentSort = context.select<Settings, SortFactor>((s) => s.getStoredCollectionSortFactor(widget.collection.filters));
    final currentExtent = context.select<Settings, double>((s) => s.getTileExtent(CollectionPage.routeName));
    final brightness = context.select<Settings, AvesThemeBrightness>((s) => s.themeBrightness);

    final effectiveExtent = (currentExtent <= 0 ? 150.0 : currentExtent).clamp(72.0, 340.0);
    final filters = widget.collection.filters.where((f) => f is! QueryFilter || !f.live).toList();
    final selection = context.watch<Selection<AvesEntry>>();

    if (selection.isSelecting) {
      return _buildBatchEditBar(context, theme, cs, selection);
    }

    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: cs.surface,
        border: Border(bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.45))),
      ),
      child: Row(
        children: [
          // Title & count
          Text(
            filters.isEmpty ? '全部图片' : filters.first.getLabel(context),
            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              '${widget.collection.entryCount}',
              style: theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant, fontWeight: FontWeight.w600),
            ),
          ),

          // Active filter chips
          if (filters.isNotEmpty) ...[
            const SizedBox(width: 8),
            Flexible(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: filters.map((filter) {
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: InputChip(
                        label: Text(filter.getLabel(context), style: const TextStyle(fontSize: 11.5)),
                        visualDensity: VisualDensity.compact,
                        onDeleted: () => widget.collection.removeFilter(filter),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
          ],

          const Spacer(),

          // Inline Search Field
          SizedBox(
            width: 210,
            height: 32,
            child: TextField(
              controller: _searchController,
              onChanged: _applySearch,
              style: const TextStyle(fontSize: 12.5),
              decoration: InputDecoration(
                hintText: '搜索文件名或标签...',
                hintStyle: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                prefixIcon: Icon(Icons.search_rounded, size: 16, color: cs.onSurfaceVariant),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        padding: EdgeInsets.zero,
                        icon: const Icon(Icons.close_rounded, size: 14),
                        onPressed: () {
                          _searchController.clear();
                          _applySearch('');
                          setState(() {});
                        },
                      )
                    : null,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 6),
                filled: true,
                fillColor: cs.surfaceContainerHighest.withValues(alpha: 0.6),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),

          const SizedBox(width: 10),

          // Layout Switcher (Mosaic / Grid / List)
          SegmentedButton<TileLayout>(
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            segments: const [
              ButtonSegment(
                value: TileLayout.mosaic,
                icon: Tooltip(message: '马赛克布局', child: Icon(Icons.view_quilt_rounded, size: 16)),
              ),
              ButtonSegment(
                value: TileLayout.grid,
                icon: Tooltip(message: '方格布局', child: Icon(Icons.grid_view_rounded, size: 16)),
              ),
              ButtonSegment(
                value: TileLayout.list,
                icon: Tooltip(message: '列表布局', child: Icon(Icons.view_list_rounded, size: 16)),
              ),
            ],
            selected: {
              if (currentLayout == TileLayout.mosaic || currentLayout == TileLayout.grid || currentLayout == TileLayout.list)
                currentLayout
              else
                TileLayout.mosaic,
            },
            onSelectionChanged: (selection) {
              settings.setTileLayout(CollectionPage.routeName, selection.first);
            },
          ),

          const SizedBox(width: 8),

          // Thumbnail Size Slider
          SizedBox(
            width: 96,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 2.5,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              ),
              child: Slider(
                min: 72,
                max: 320,
                value: effectiveExtent,
                onChanged: (v) => settings.setTileExtent(CollectionPage.routeName, v),
              ),
            ),
          ),

          // Sort Menu
          PopupMenuButton<SortFactor>(
            tooltip: '排序方式',
            icon: const Icon(Icons.sort_rounded, size: 19),
            onSelected: (factor) => settings.setStoredCollectionSortFactor(widget.collection.filters, factor),
            itemBuilder: (_) => [
              _sortItem(SortFactor.date, '按日期', currentSort),
              _sortItem(SortFactor.albumItemName, '按名称', currentSort),
              _sortItem(SortFactor.size, '按体积', currentSort),
              _sortItem(SortFactor.rating, '按评分', currentSort),
              _sortItem(SortFactor.random, '随机漫游', currentSort),
            ],
          ),

          // Light / Dark Mode Toggle
          Tooltip(
            message: brightness == AvesThemeBrightness.light ? '当前：浅色模式（点击切换深色）' : '当前：深色模式（点击切换浅色）',
            child: IconButton(
              icon: Icon(
                brightness == AvesThemeBrightness.light ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                size: 18,
              ),
              onPressed: () {
                settings.themeBrightness = brightness == AvesThemeBrightness.light
                    ? AvesThemeBrightness.dark
                    : AvesThemeBrightness.light;
              },
            ),
          ),

          // Multi-select edit mode toggle
          Tooltip(
            message: '多选编辑（批量移动 / 复制 / 打标 / 旋转 / 删除）',
            child: IconButton(
              icon: const Icon(Icons.checklist_rounded, size: 18),
              onPressed: () => selection.select(),
            ),
          ),

          // Quick Create Album Button
          if (MacosFolderManager.instance.hasFolders)
            Tooltip(
              message: '新建相册',
              child: IconButton(
                icon: const Icon(Icons.create_new_folder_rounded, size: 18),
                onPressed: () => _showQuickCreateAlbumDialog(context),
              ),
            ),

          // Quick Choose Folder Button
          Tooltip(
            message: '选择要访问的图片文件夹',
            child: IconButton(
              icon: const Icon(Icons.folder_open_rounded, size: 18),
              onPressed: () async {
                if (await MacosFolderManager.instance.chooseSingleFolder()) {
                  await widget.onFoldersChanged();
                }
              },
            ),
          ),

          // Refresh Button
          Tooltip(
            message: '刷新图库 (⌘R)',
            child: IconButton(
              icon: const Icon(Icons.refresh_rounded, size: 18),
              onPressed: widget.onRefresh,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBatchEditBar(
    BuildContext context,
    ThemeData theme,
    ColorScheme cs,
    Selection<AvesEntry> selection,
  ) {
    final count = selection.selectedItemCount;
    final hasSelection = count > 0;
    final delegate = EntrySetActionDelegate();

    Widget actionBtn(IconData icon, String label, EntrySetAction action, {Color? color}) {
      return Tooltip(
        message: label,
        child: TextButton.icon(
          style: TextButton.styleFrom(
            foregroundColor: color ?? cs.onSurface,
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            minimumSize: const Size(0, 32),
          ),
          onPressed: hasSelection ? () => delegate.onActionSelected(context, action) : null,
          icon: Icon(icon, size: 16),
          label: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
        ),
      );
    }

    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: cs.primaryContainer.withValues(alpha: 0.35),
        border: Border(bottom: BorderSide(color: cs.primary.withValues(alpha: 0.35))),
      ),
      child: Row(
        children: [
          Text(
            '已选 $count 项',
            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700, color: cs.primary),
          ),
          const SizedBox(width: 10),
          TextButton(
            onPressed: () => selection.addToSelection(widget.collection.sortedEntries),
            child: const Text('全选', style: TextStyle(fontSize: 12)),
          ),
          TextButton(
            onPressed: selection.clearSelection,
            child: const Text('清空', style: TextStyle(fontSize: 12)),
          ),
          const VerticalDivider(width: 16, indent: 12, endIndent: 12),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  actionBtn(Icons.drive_file_move_rounded, '移动到相册', EntrySetAction.move),
                  actionBtn(Icons.copy_rounded, '复制到相册', EntrySetAction.copy),
                  actionBtn(Icons.label_rounded, '标签', EntrySetAction.editTags),
                  actionBtn(Icons.star_rounded, '评分', EntrySetAction.editRating),
                  actionBtn(Icons.drive_file_rename_outline_rounded, '重命名', EntrySetAction.rename),
                  actionBtn(Icons.rotate_right_rounded, '旋转', EntrySetAction.rotateCW),
                  actionBtn(Icons.flip_rounded, '翻转', EntrySetAction.flip),
                  actionBtn(Icons.favorite_rounded, '收藏', EntrySetAction.toggleFavourite),
                  actionBtn(Icons.delete_outline_rounded, '删除', EntrySetAction.delete, color: cs.error),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              minimumSize: const Size(0, 32),
            ),
            onPressed: () => selection.browse(),
            child: const Text('完成', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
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

  PopupMenuItem<SortFactor> _sortItem(SortFactor value, String label, SortFactor current) {
    return PopupMenuItem(
      value: value,
      child: Row(
        children: [
          Icon(current == value ? Icons.check_rounded : Icons.circle_outlined, size: 16),
          const SizedBox(width: 8),
          Text(label),
        ],
      ),
    );
  }
}
