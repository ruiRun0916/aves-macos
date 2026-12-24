import 'dart:io';

import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/favourites.dart';
import 'package:aves/model/filters/covered/stored_album.dart';
import 'package:aves/model/filters/covered/tag.dart';
import 'package:aves/model/filters/favourite.dart';
import 'package:aves/model/filters/filters.dart';
import 'package:aves/model/filters/mime.dart';
import 'package:aves/model/filters/trash.dart';
import 'package:aves/model/filters/type.dart';
import 'package:aves/model/selection.dart';
import 'package:aves/model/settings/settings.dart';
import 'package:aves/model/source/collection_lens.dart';
import 'package:aves/model/source/collection_source.dart';
import 'package:aves/services/common/image_op_events.dart';
import 'package:aves/services/common/services.dart';
import 'package:aves/services/macos/macos_folder_manager.dart';
import 'package:aves/services/media/enums.dart';
import 'package:aves/widgets/collection/collection_page.dart';
import 'package:aves/widgets/desktop/macos_drag_controller.dart';
import 'package:aves/widgets/desktop/macos_ui.dart';
import 'package:aves/widgets/settings/settings_page.dart';
import 'package:aves/widgets/stats/stats_page.dart';
import 'package:aves_model/aves_model.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

class DesktopSidebar extends StatefulWidget {
  final double width;
  final CollectionLens collection;
  final Future<void> Function() onFoldersChanged;

  const DesktopSidebar({
    super.key,
    this.width = 236.0,
    required this.collection,
    required this.onFoldersChanged,
  });

  @override
  State<DesktopSidebar> createState() => _DesktopSidebarState();
}

class _DesktopSidebarState extends State<DesktopSidebar> {
  final MacosFolderManager _folderManager = MacosFolderManager.instance;
  final List<_DropZoneState> _dropZones = [];

  @override
  void initState() {
    super.initState();
    _folderManager.addListener(_onChanged);
    _folderManager.init();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _registerDropZones();
      MacosDesktopDragController.instance.setOnMoveCompleted(_onExternalMoveCompleted);
    });
  }

  @override
  void dispose() {
    _folderManager.removeListener(_onChanged);
    for (final zone in _dropZones) {
      MacosDesktopDragController.instance.unregisterDropZone(zone.code);
    }
    _dropZones.clear();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) => _registerDropZones());
  }

  void _onExternalMoveCompleted() {
    if (!mounted) return;
    setState(() {});
  }

  /// Registers the current screen rectangles of every drop target (albums,
  /// favourites, trash) with the pointer-level drag controller so drops work
  /// even when Flutter's gesture arena is bypassed.
  void _registerDropZones() {
    if (!mounted) return;
    final controller = MacosDesktopDragController.instance;
    for (final zone in _dropZones) {
      controller.unregisterDropZone(zone.code);
    }
    _dropZones.clear();

    final source = context.read<CollectionSource>();
    void add(String code, Future<void> Function(List<AvesEntry>, bool) handler) {
      final ctx = zoneKeys[code]?.currentContext;
      if (ctx == null) return;
      final box = ctx.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) return;
      final rect = Rect.fromPoints(box.localToGlobal(Offset.zero), box.localToGlobal(box.size.bottomRight(Offset.zero)));
      controller.registerDropZone(
        code: code,
        state: this,
        rect: rect,
        handler: handler,
      );
      _dropZones.add(_DropZoneState(code: code, rect: rect));
    }

    add('favourites', (entries, _) => _handleDropToFavourites(entries));
    if (settings.enableBin) {
      add('trash', (entries, _) => _handleDropToTrash(entries));
    }
    for (final album in source.rawAlbums) {
      add('album:$album', (entries, copy) => _handleDropToAlbum(album, entries, copy: copy));
    }
  }

  final Map<String, GlobalKey> zoneKeys = {};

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

  Future<void> _handleDropToAlbum(String albumPath, List<AvesEntry> entries, {required bool copy}) async {
    final toMove = entries.where((e) => e.directory != albumPath).toList();
    if (toMove.isEmpty) {
      showMacosToast(context, '图片已在「${p.basename(albumPath)}」中', icon: Icons.info_outline_rounded);
      return;
    }

    final source = context.read<CollectionSource>();
    final selection = context.read<Selection<AvesEntry>>();
    final movedOps = <MoveOpEvent>{};

    await for (final op in mediaEditService.move(
      entriesByDestination: {albumPath: toMove},
      copy: copy,
      nameConflictStrategy: NameConflictStrategy.rename,
    )) {
      if (op.success && !op.skipped) {
        movedOps.add(op);
      }
    }

    if (movedOps.isNotEmpty) {
      await source.updateAfterMove(
        todoEntries: toMove.toSet(),
        moveType: copy ? MoveType.copy : MoveType.move,
        destinationAlbums: {albumPath},
        movedOps: movedOps,
      );
      if (selection.isSelecting) {
        selection.browse();
      }
      if (context.mounted) {
        showMacosToast(
          context,
          '${copy ? "已复制" : "已移动"} ${movedOps.length} 张图片到「${p.basename(albumPath)}」',
          icon: Icons.drive_file_move_rounded,
        );
      }
      widget.onFoldersChanged();
    }
  }

  Future<void> _handleDropToFavourites(List<AvesEntry> entries) async {
    await favourites.add(entries.toSet());
    if (context.mounted) {
      showMacosToast(context, '已收藏 ${entries.length} 张图片', icon: Icons.favorite_rounded);
    }
  }

  Future<void> _handleDropToTrash(List<AvesEntry> entries) async {
    final source = context.read<CollectionSource>();
    final selection = context.read<Selection<AvesEntry>>();
    final deletedUris = <String>{};
    await for (final op in mediaEditService.delete(entries: entries)) {
      if (op.success) {
        deletedUris.add(op.uri);
      }
    }
    if (deletedUris.isNotEmpty) {
      await source.removeEntries(deletedUris, includeTrash: true);
      if (selection.isSelecting) {
        selection.browse();
      }
      if (context.mounted) {
        showMacosToast(context, '已将 ${deletedUris.length} 张图片移到废纸篓', icon: Icons.delete_outline_rounded);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    final source = context.watch<CollectionSource>();
    final albums = source.rawAlbums.toList()..sort(source.compareAlbumsByName);
    final tags = source.sortedTags;
    final folders = _folderManager.folders;

    return Container(
      width: widget.width,
      color: palette.sidebarBg,
      child: Column(
        children: [
          // Reserve space for native macOS traffic lights (fullSizeContentView)
          const SizedBox(height: 28),
          // 1. Active Folders (clean Finder-style)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 2),
            child: Row(
              children: [
                Text(
                  '访问目录',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: palette.secondaryText,
                    letterSpacing: 0.2,
                  ),
                ),
                const Spacer(),
                MacosToolbarButton(
                  icon: Icons.folder_open_rounded,
                  tooltip: '切换访问目录 (⌘O)',
                  size: 22,
                  onPressed: () async {
                    if (await _folderManager.chooseSingleFolder()) {
                      await widget.onFoldersChanged();
                    }
                  },
                ),
                MacosToolbarButton(
                  icon: Icons.add_rounded,
                  tooltip: '追加文件夹',
                  size: 22,
                  onPressed: () async {
                    if (await _folderManager.addFolder()) {
                      await widget.onFoldersChanged();
                    }
                  },
                ),
              ],
            ),
          ),
          if (folders.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              child: _SidebarNavItem(
                icon: Icons.folder_open_rounded,
                iconColor: palette.accent,
                label: '选择图片文件夹...',
                selected: false,
                onTap: () async {
                  if (await _folderManager.chooseSingleFolder()) {
                    await widget.onFoldersChanged();
                  }
                },
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Column(
                children: folders.map((folderPath) {
                  return _SidebarFolderRow(
                    folderPath: folderPath,
                    onRemove: () async {
                      await _folderManager.removeFolder(folderPath);
                      await widget.onFoldersChanged();
                    },
                  );
                }).toList(),
              ),
            ),

          const SizedBox(height: 6),

          // 2. Scrollable Navigation Sections
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              children: [
                _sectionHeader(palette, '图库'),
                _SidebarNavItem(
                  icon: Icons.photo_library_outlined,
                  label: '全部图片',
                  count: source.visibleEntries.length,
                  selected: _isFilterActive(null),
                  onTap: () => _navigateToFilters({}),
                ),
                _SidebarNavItem(
                  dropKey: 'favourites',
                  zoneKeys: zoneKeys,
                  icon: Icons.favorite_rounded,
                  iconColor: const Color(0xFFFF375F),
                  label: '收藏',
                  count: favourites.count,
                  selected: _isFilterActive(FavouriteFilter.instance),
                  onTap: () => _navigateToFilters({FavouriteFilter.instance}),
                ),
                _SidebarNavItem(
                  icon: Icons.gif_box_outlined,
                  iconColor: const Color(0xFF30D158),
                  label: '动图',
                  selected: _isFilterActive(TypeFilter.animated),
                  onTap: () => _navigateToFilters({TypeFilter.animated}),
                ),
                _SidebarNavItem(
                  icon: Icons.movie_outlined,
                  iconColor: const Color(0xFFFF9F0A),
                  label: '视频',
                  selected: _isFilterActive(MimeFilter.video),
                  onTap: () => _navigateToFilters({MimeFilter.video}),
                ),
                if (settings.enableBin)
                  _SidebarNavItem(
                    dropKey: 'trash',
                    zoneKeys: zoneKeys,
                    icon: Icons.delete_outline_rounded,
                    label: '回收站',
                    count: source.trashedEntries.length,
                    selected: _isFilterActive(TrashFilter.instance),
                    dropColor: palette.destructive,
                    onTap: () => _navigateToFilters({TrashFilter.instance}),
                  ),

                if (folders.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 0, 4),
                    child: Row(
                      children: [
                        Text(
                          '相册 (${albums.length})',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: palette.secondaryText,
                            letterSpacing: 0.2,
                          ),
                        ),
                        const Spacer(),
                        MacosToolbarButton(
                          icon: Icons.create_new_folder_outlined,
                          tooltip: '新建相册',
                          size: 22,
                          onPressed: () => _showCreateAlbumDialog(context, parentFolder: folders.first),
                        ),
                      ],
                    ),
                  ),
                  if (albums.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      child: Text(
                        '暂无子相册，点击 + 新建',
                        style: TextStyle(fontSize: 12, color: palette.secondaryText),
                      ),
                    ),
                  ...albums.map((album) {
                    final filter = StoredAlbumFilter(album, source.getStoredAlbumDisplayName(context, album));
                    final code = 'album:$album';
                    return _SidebarNavItem(
                      dropKey: code,
                      zoneKeys: zoneKeys,
                      icon: Icons.folder_outlined,
                      label: p.basename(album),
                      count: source.albumEntryCount(filter),
                      selected: _isFilterActive(filter),
                      onTap: () => _navigateToFilters({filter}),
                      onSecondaryTapUp: (details) => _showAlbumContextMenu(context, album, details.globalPosition),
                    );
                  }),
                ],

                if (tags.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _sectionHeader(palette, '标签 (${tags.length})'),
                  ...tags.take(40).map((tag) {
                    final filter = TagFilter(tag);
                    return _SidebarNavItem(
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
          Container(height: 1, color: palette.divider),
          Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                MacosToolbarButton(
                  icon: Icons.bar_chart_rounded,
                  tooltip: '图库统计',
                  size: 26,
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
                MacosToolbarButton(
                  icon: settings.themeBrightness == AvesThemeBrightness.light ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                  tooltip: '切换浅色 / 深色模式',
                  size: 26,
                  onPressed: () {
                    settings.themeBrightness = settings.themeBrightness == AvesThemeBrightness.light
                        ? AvesThemeBrightness.dark
                        : AvesThemeBrightness.light;
                  },
                ),
                MacosToolbarButton(
                  icon: Icons.launch_rounded,
                  tooltip: '在访达中打开当前目录',
                  size: 26,
                  onPressed: folders.isEmpty ? null : () => appService.open(folders.first, 'inode/directory', forceChooser: false),
                ),
                MacosToolbarButton(
                  icon: Icons.settings_outlined,
                  tooltip: '设置',
                  size: 26,
                  onPressed: () {
                    Navigator.maybeOf(context)?.push(
                      MaterialPageRoute(
                        settings: const RouteSettings(name: SettingsPage.routeName),
                        builder: (_) => const SettingsPage(),
                      ),
                    );
                  },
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
      WidgetsBinding.instance.addPostFrameCallback((_) => _registerDropZones());
    } catch (_) {}
  }

  Future<void> _showAlbumContextMenu(BuildContext context, String albumPath, Offset globalPosition) async {
    final chosen = await showMacosContextMenu<String>(
      context: context,
      position: globalPosition,
      items: const [
        MacosMenuItem(value: 'new_sub', label: '新建子相册...', icon: Icons.create_new_folder_outlined),
        MacosMenuItem(value: 'rename', label: '重命名相册...', icon: Icons.drive_file_rename_outline_rounded),
        MacosMenuItem(value: 'finder', label: '在访达中显示', icon: Icons.folder_open_rounded),
        MacosMenuDivider(),
        MacosMenuItem(value: 'delete_empty', label: '删除空相册', icon: Icons.delete_outline_rounded, destructive: true),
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
            showMacosToast(context, '相册不为空，无法直接删除', icon: Icons.warning_amber_rounded);
          }
        } catch (_) {}
    }
  }

  Widget _sectionHeader(MacosPalette palette, String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: palette.secondaryText,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}

class _DropZoneState {
  final String code;
  final Rect rect;
  const _DropZoneState({required this.code, required this.rect});
}

class _SidebarFolderRow extends StatefulWidget {
  final String folderPath;
  final VoidCallback onRemove;

  const _SidebarFolderRow({
    required this.folderPath,
    required this.onRemove,
  });

  @override
  State<_SidebarFolderRow> createState() => _SidebarFolderRowState();
}

class _SidebarFolderRowState extends State<_SidebarFolderRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    final name = p.basename(widget.folderPath);

    return Tooltip(
      message: widget.folderPath,
      waitDuration: const Duration(milliseconds: 500),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Container(
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: _hovered ? palette.controlHover : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            children: [
              Icon(Icons.folder_rounded, size: 15, color: palette.accent),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: palette.primaryText,
                  ),
                ),
              ),
              if (_hovered)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onRemove,
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: Icon(Icons.close_rounded, size: 13, color: palette.secondaryText),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SidebarNavItem extends StatefulWidget {
  final String? dropKey;
  final Map<String, GlobalKey>? zoneKeys;
  final IconData icon;
  final Color? iconColor;
  final String label;
  final int? count;
  final bool selected;
  final Color? dropColor;
  final VoidCallback onTap;
  final void Function(TapUpDetails)? onSecondaryTapUp;

  const _SidebarNavItem({
    super.key,
    this.dropKey,
    this.zoneKeys,
    required this.icon,
    this.iconColor,
    required this.label,
    this.count,
    required this.selected,
    this.dropColor,
    required this.onTap,
    this.onSecondaryTapUp,
  });

  @override
  State<_SidebarNavItem> createState() => _SidebarNavItemState();
}

class _SidebarNavItemState extends State<_SidebarNavItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    final controller = MacosDesktopDragController.instance;
    final dropKey = widget.dropKey;
    final dropHighlighted = dropKey != null && controller.isHovered(dropKey);
    final dropAccent = widget.dropColor ?? palette.accent;
    final bgColor = dropHighlighted
        ? dropAccent.withValues(alpha: 0.18)
        : widget.selected
            ? palette.selectedBg
            : _hovered
                ? palette.controlHover
                : Colors.transparent;

    final key = dropKey != null ? (widget.zoneKeys?.putIfAbsent(dropKey, () => GlobalKey()) ?? widget.zoneKeys?[dropKey]) : null;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 0.5),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onSecondaryTapUp: widget.onSecondaryTapUp,
          child: AnimatedContainer(
            key: key,
            duration: const Duration(milliseconds: 80),
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(6),
              border: dropHighlighted ? Border.all(color: dropAccent, width: 1.5) : null,
            ),
            child: Row(
              children: [
                Icon(
                  widget.icon,
                  size: 15,
                  color: dropHighlighted
                      ? dropAccent
                      : widget.selected
                          ? palette.accent
                          : (widget.iconColor ?? palette.secondaryText),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: widget.selected || dropHighlighted ? FontWeight.w600 : FontWeight.w400,
                      color: dropHighlighted
                          ? dropAccent
                          : widget.selected
                              ? palette.selectedFg
                              : palette.primaryText,
                    ),
                  ),
                ),
                if (dropHighlighted)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                      color: dropAccent,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      controller.isCopyMode ? '复制' : '移入',
                      style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Colors.white),
                    ),
                  )
                else if (widget.count != null)
                  Text(
                    '${widget.count}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: widget.selected ? palette.selectedFg : palette.secondaryText,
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
