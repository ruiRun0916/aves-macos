import 'dart:io';

import 'package:aves/model/favourites.dart';
import 'package:aves/model/filters/covered/stored_album.dart';
import 'package:aves/model/filters/covered/tag.dart';
import 'package:aves/model/filters/favourite.dart';
import 'package:aves/model/filters/filters.dart';
import 'package:aves/model/filters/mime.dart';
import 'package:aves/model/filters/trash.dart';
import 'package:aves/model/filters/type.dart';
import 'package:aves/model/settings/settings.dart';
import 'package:aves/model/source/collection_lens.dart';
import 'package:aves/model/source/collection_source.dart';
import 'package:aves/services/common/services.dart';
import 'package:aves/services/macos/macos_folder_manager.dart';
import 'package:aves/widgets/collection/collection_page.dart';
import 'package:aves/widgets/settings/settings_page.dart';
import 'package:aves/widgets/stats/stats_page.dart';
import 'package:aves_model/aves_model.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

class DesktopSidebar extends StatefulWidget {
  final CollectionLens collection;
  final Future<void> Function() onFoldersChanged;

  const DesktopSidebar({
    super.key,
    required this.collection,
    required this.onFoldersChanged,
  });

  @override
  State<DesktopSidebar> createState() => _DesktopSidebarState();
}

class _DesktopSidebarState extends State<DesktopSidebar> {
  final MacosFolderManager _folderManager = MacosFolderManager.instance;

  @override
  void initState() {
    super.initState();
    _folderManager.addListener(_onChanged);
    _folderManager.init();
  }

  @override
  void dispose() {
    _folderManager.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  void _navigateToFilters(Set<CollectionFilter> filters) {
    final source = context.read<CollectionSource>();
    CollectionPage.goToTopLevel(
      context: context,
      source: source,
      filters: filters,
    );
  }

  bool _isFilterActive(CollectionFilter? filter) {
    final active = widget.collection.filters;
    if (filter == null) return active.isEmpty;
    return active.length == 1 && active.contains(filter);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final source = context.watch<CollectionSource>();
    final albums = source.rawAlbums.toList()..sort(source.compareAlbumsByName);
    final tags = source.sortedTags;
    final folders = _folderManager.folders;

    return Container(
      width: 248,
      color: cs.surfaceContainerLow,
      child: Column(
        children: [
          // 1. Folder Selector Card (always shows exact active folder(s))
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: cs.surfaceContainer,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.folder_special_rounded, size: 15, color: cs.primary),
                      const SizedBox(width: 6),
                      Text(
                        '当前访问目录',
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: cs.onSurface,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '${folders.length} 个',
                        style: theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (folders.isEmpty)
                    Text(
                      '未选择文件夹，请先指定图片目录',
                      style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    )
                  else
                    ...folders.map((folderPath) {
                      final name = p.basename(folderPath);
                      return Tooltip(
                        message: folderPath,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Row(
                            children: [
                              Icon(Icons.folder_rounded, size: 14, color: cs.primary),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        fontWeight: FontWeight.w600,
                                        color: cs.onSurface,
                                      ),
                                    ),
                                    Text(
                                      folderPath,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.labelSmall?.copyWith(
                                        fontSize: 10,
                                        color: cs.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              InkWell(
                                borderRadius: BorderRadius.circular(4),
                                onTap: () async {
                                  await _folderManager.removeFolder(folderPath);
                                  await widget.onFoldersChanged();
                                },
                                child: Padding(
                                  padding: const EdgeInsets.all(3),
                                  child: Icon(Icons.close_rounded, size: 13, color: cs.onSurfaceVariant),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.tonalIcon(
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                            minimumSize: const Size(0, 30),
                            textStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                          ),
                          onPressed: () async {
                            if (await _folderManager.chooseSingleFolder()) {
                              await widget.onFoldersChanged();
                            }
                          },
                          icon: const Icon(Icons.folder_open_rounded, size: 14),
                          label: const Text('选择文件夹'),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Tooltip(
                        message: '追加一个文件夹',
                        child: IconButton.filledTonal(
                          style: IconButton.styleFrom(
                            minimumSize: const Size(30, 30),
                            padding: EdgeInsets.zero,
                          ),
                          onPressed: () async {
                            if (await _folderManager.addFolder()) {
                              await widget.onFoldersChanged();
                            }
                          },
                          icon: const Icon(Icons.add_rounded, size: 16),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          // 2. Scrollable Navigation Sections
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              children: [
                _sectionHeader(theme, '图库'),
                _navItem(
                  context: context,
                  icon: Icons.photo_library_rounded,
                  label: '全部图片',
                  count: source.visibleEntries.length,
                  selected: _isFilterActive(null),
                  onTap: () => _navigateToFilters({}),
                ),
                _navItem(
                  context: context,
                  icon: Icons.favorite_rounded,
                  iconColor: Colors.pinkAccent,
                  label: '收藏',
                  count: favourites.count,
                  selected: _isFilterActive(FavouriteFilter.instance),
                  onTap: () => _navigateToFilters({FavouriteFilter.instance}),
                ),
                _navItem(
                  context: context,
                  icon: Icons.gif_box_rounded,
                  iconColor: Colors.tealAccent.shade400,
                  label: '动图',
                  selected: _isFilterActive(TypeFilter.animated),
                  onTap: () => _navigateToFilters({TypeFilter.animated}),
                ),
                _navItem(
                  context: context,
                  icon: Icons.movie_rounded,
                  iconColor: Colors.amber,
                  label: '视频',
                  selected: _isFilterActive(MimeFilter.video),
                  onTap: () => _navigateToFilters({MimeFilter.video}),
                ),
                if (settings.enableBin)
                  _navItem(
                    context: context,
                    icon: Icons.delete_outline_rounded,
                    label: '回收站',
                    count: source.trashedEntries.length,
                    selected: _isFilterActive(TrashFilter.instance),
                    onTap: () => _navigateToFilters({TrashFilter.instance}),
                  ),

                if (folders.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(child: _sectionHeader(theme, '子文件夹 (${albums.length})')),
                      Tooltip(
                        message: '新建相册',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: () => _showCreateAlbumDialog(context, parentFolder: folders.first),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.create_new_folder_rounded, size: 14, color: cs.primary),
                                const SizedBox(width: 4),
                                Text('新建', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: cs.primary)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (albums.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      child: Text('暂无子相册，点击右上角新建', style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                    ),
                  ...albums.map((album) {
                    final filter = StoredAlbumFilter(album, source.getStoredAlbumDisplayName(context, album));
                    return GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onSecondaryTapUp: (details) => _showAlbumContextMenu(context, album, details.globalPosition),
                      child: _navItem(
                        context: context,
                        icon: Icons.folder_outlined,
                        label: p.basename(album),
                        count: source.albumEntryCount(filter),
                        selected: _isFilterActive(filter),
                        onTap: () => _navigateToFilters({filter}),
                      ),
                    );
                  }),
                ],

                if (tags.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _sectionHeader(theme, '标签 (${tags.length})'),
                  ...tags.take(40).map((tag) {
                    final filter = TagFilter(tag);
                    return _navItem(
                      context: context,
                      icon: Icons.tag_rounded,
                      label: tag,
                      count: source.tagEntryCount(filter),
                      selected: _isFilterActive(filter),
                      onTap: () => _navigateToFilters({filter}),
                    );
                  }),
                ],
              ],
            ),
          ),

          // 3. Bottom Quick Utility Row
          Divider(height: 1, color: cs.outlineVariant.withValues(alpha: 0.4)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Tooltip(
                  message: '图库统计',
                  child: IconButton(
                    icon: const Icon(Icons.bar_chart_rounded, size: 18),
                    onPressed: () {
                      Navigator.maybeOf(context)?.push(
                        MaterialPageRoute(
                          settings: const RouteSettings(name: StatsPage.routeName),
                          builder: (_) => StatsPage(
                            entries: widget.collection.sortedEntries.toSet(),
                            source: source,
                            parentCollection: widget.collection,
                          ),
                        ),
                      );
                    },
                  ),
                ),
                Tooltip(
                  message: '切换浅色 / 深色模式',
                  child: IconButton(
                    icon: Icon(
                      settings.themeBrightness == AvesThemeBrightness.light ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                      size: 18,
                    ),
                    onPressed: () {
                      settings.themeBrightness = settings.themeBrightness == AvesThemeBrightness.light
                          ? AvesThemeBrightness.dark
                          : AvesThemeBrightness.light;
                    },
                  ),
                ),
                Tooltip(
                  message: '设置',
                  child: IconButton(
                    icon: const Icon(Icons.settings_rounded, size: 18),
                    onPressed: () {
                      Navigator.maybeOf(context)?.push(
                        MaterialPageRoute(
                          settings: const RouteSettings(name: SettingsPage.routeName),
                          builder: (_) => const SettingsPage(),
                        ),
                      );
                    },
                  ),
                ),
                Tooltip(
                  message: '在访达中打开当前目录',
                  child: IconButton(
                    icon: const Icon(Icons.launch_rounded, size: 18),
                    onPressed: folders.isEmpty ? null : () => appService.open(folders.first, 'inode/directory', forceChooser: false),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showCreateAlbumDialog(BuildContext context, {required String parentFolder}) async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('新建相册'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('将在 ${p.basename(parentFolder)} 下创建文件夹：', style: Theme.of(ctx).textTheme.bodySmall),
            const SizedBox(height: 10),
            TextField(
              controller: controller,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: '输入相册名称',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(controller.text.trim()), child: const Text('创建')),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty || !context.mounted) return;

    final newPath = p.join(parentFolder, name);
    try {
      await Directory(newPath).create(recursive: true);
      if (context.mounted) {
        context.read<CollectionSource>().createStoredAlbum(newPath);
      }
      setState(() {});
    } catch (_) {}
  }

  Future<void> _showAlbumContextMenu(BuildContext context, String albumPath, Offset globalPosition) async {
    final chosen = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(globalPosition.dx, globalPosition.dy, globalPosition.dx + 1, globalPosition.dy + 1),
      items: const [
        PopupMenuItem(value: 'new_sub', child: Text('新建子相册...')),
        PopupMenuItem(value: 'rename', child: Text('重命名相册...')),
        PopupMenuItem(value: 'finder', child: Text('在访达中显示')),
        PopupMenuDivider(),
        PopupMenuItem(value: 'delete_empty', child: Text('删除空相册')),
      ],
    );
    if (chosen == null || !context.mounted) return;

    switch (chosen) {
      case 'new_sub':
        await _showCreateAlbumDialog(context, parentFolder: albumPath);
      case 'rename':
        final controller = TextEditingController(text: p.basename(albumPath));
        final newName = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('重命名相册'),
            content: TextField(
              controller: controller,
              autofocus: true,
              decoration: const InputDecoration(border: OutlineInputBorder()),
              onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('取消')),
              FilledButton(onPressed: () => Navigator.of(ctx).pop(controller.text.trim()), child: const Text('确定')),
            ],
          ),
        );
        controller.dispose();
        if (newName != null && newName.isNotEmpty && newName != p.basename(albumPath)) {
          final destPath = p.join(p.dirname(albumPath), newName);
          try {
            await Directory(albumPath).rename(destPath);
            await widget.onFoldersChanged();
          } catch (_) {}
        }
      case 'finder':
        await appService.open(albumPath, 'inode/directory', forceChooser: false);
      case 'delete_empty':
        try {
          final dir = Directory(albumPath);
          if (dir.existsSync() && dir.listSync().isEmpty) {
            await dir.delete();
            await widget.onFoldersChanged();
          } else if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('相册不为空，无法直接删除')));
          }
        } catch (_) {}
    }
  }

  Widget _sectionHeader(ThemeData theme, String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
      child: Text(
        title,
        style: theme.textTheme.labelSmall?.copyWith(
          fontWeight: FontWeight.w700,
          color: theme.colorScheme.onSurfaceVariant,
          letterSpacing: 0.4,
        ),
      ),
    );
  }

  Widget _navItem({
    required BuildContext context,
    required IconData icon,
    Color? iconColor,
    required String label,
    int? count,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: selected ? cs.primaryContainer.withValues(alpha: 0.65) : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 16,
                  color: selected ? cs.primary : (iconColor ?? cs.onSurfaceVariant),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                      color: selected ? cs.onPrimaryContainer : cs.onSurface,
                    ),
                  ),
                ),
                if (count != null)
                  Text(
                    '$count',
                    style: TextStyle(
                      fontSize: 11,
                      color: selected ? cs.primary : cs.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
