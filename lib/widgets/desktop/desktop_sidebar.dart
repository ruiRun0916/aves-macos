import 'dart:io';

import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/favourites.dart';
import 'package:aves/model/filters/covered/stored_album.dart';
import 'package:aves/model/filters/covered/tag.dart';
import 'package:aves/model/filters/favourite.dart';
import 'package:aves/model/filters/filters.dart';
import 'package:aves/model/filters/mime.dart';
import 'package:aves/model/filters/recent.dart';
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
import 'package:aves/widgets/common/thumbnail/image.dart';
import 'package:aves/widgets/desktop/macos_drag_controller.dart';
import 'package:aves/widgets/desktop/macos_ui.dart';
import 'package:aves/widgets/settings/settings_page.dart';
import 'package:aves_model/aves_model.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

/// Sidebar styled directly after Apple Photos on macOS:
/// - Blue outline icons + neutral gray selection pill
/// - Collapsible sections ("图库", "所有相簿") with thin chevrons
/// - Hierarchical album rows with real 28x28 cover thumbnails
/// - Drag-and-drop target support for moving photos into albums
class DesktopSidebar extends StatefulWidget {
  final double width;
  final bool collapsed;
  final CollectionLens collection;
  final Future<void> Function() onFoldersChanged;

  const DesktopSidebar({
    super.key,
    this.width = 280.0,
    this.collapsed = false,
    required this.collection,
    required this.onFoldersChanged,
  });

  @override
  State<DesktopSidebar> createState() => _DesktopSidebarState();
}

class _DesktopSidebarState extends State<DesktopSidebar> {
  static const _photosBlue = Color(0xFF0A84FF);
  bool _libraryExpanded = true;
  bool _albumsExpanded = true;
  final Set<String> _expandedFolders = {};
  bool _autoExpandedOnce = false;

  final MacosFolderManager _folderManager = MacosFolderManager.instance;
  final Map<String, GlobalKey> zoneKeys = {};

  @override
  void initState() {
    super.initState();
    _folderManager.addListener(_onChanged);
    _folderManager.init();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      MacosDesktopDragController.instance.setOnMoveCompleted(_onExternalMoveCompleted);
      MacosDesktopDragController.instance.setOnHoverChanged(_onDropHoverChanged);
    });
  }

  @override
  void dispose() {
    _folderManager.removeListener(_onChanged);
    MacosDesktopDragController.instance.setOnHoverChanged(() {});
    super.dispose();
  }

  void _onDropHoverChanged() {
    if (mounted) setState(() {});
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  void _onExternalMoveCompleted() {
    if (!mounted) return;
    setState(() {});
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
      if (selection.isSelecting) selection.browse();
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
      if (op.success) deletedUris.add(op.uri);
    }
    if (deletedUris.isNotEmpty) {
      await source.removeEntries(deletedUris, includeTrash: true);
      if (selection.isSelecting) selection.browse();
      if (context.mounted) {
        showMacosToast(context, '已将 ${deletedUris.length} 张图片移到废纸篓', icon: Icons.delete_outline_rounded);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final sidebarBg = isDark ? const Color(0xFF232326) : const Color(0xFFF2F2F5);
    final hairline = isDark ? const Color(0x1FFFFFFF) : const Color(0x1A000000);
    final dividerText = isDark ? const Color(0xFF98989D) : const Color(0xFF6E6E73);

    final source = context.watch<CollectionSource>();
    final rawAlbums = source.rawAlbums.toList()..sort(source.compareAlbumsByName);
    final folders = _folderManager.folders;

    // Build parent->children map for hierarchical tree like Apple Photos
    final Set<String> albumSet = rawAlbums.toSet();
    final Map<String, List<String>> childrenMap = {};
    final List<String> topLevelAlbums = [];
    if (!_autoExpandedOnce && rawAlbums.isNotEmpty) {
      _autoExpandedOnce = true;
      for (final album in rawAlbums) {
        final hasChild = rawAlbums.any((other) => other != album && p.dirname(other) == album);
        if (hasChild) _expandedFolders.add(album);
      }
    }
    for (final album in rawAlbums) {
      final parent = p.dirname(album);
      if (albumSet.contains(parent)) {
        childrenMap.putIfAbsent(parent, () => []).add(album);
      } else {
        topLevelAlbums.add(album);
      }
    }

    return LayoutBuilder(
      builder: (context, _) {
        WidgetsBinding.instance.addPostFrameCallback((__) {
          final box = context.findRenderObject() as RenderBox?;
          if (box != null && box.hasSize) {
            MacosDesktopDragController.instance.sidebarRightEdge = widget.collapsed ? 0 : box.localToGlobal(Offset(box.size.width, 0)).dx;
          }
        });
        return Container(
      width: widget.width,
      color: sidebarBg,
      child: Column(
        children: [
          // Native traffic-light region (fullSizeContentView)
          const SizedBox(height: 58),

          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: [
                // ---- 图库 section ----
                _SectionDisclosureHeader(
                  title: '图库',
                  expanded: _libraryExpanded,
                  textColor: dividerText,
                  onToggle: () => setState(() => _libraryExpanded = !_libraryExpanded),
                ),
                if (_libraryExpanded) ...[
                  _ApplePhotosNavRow(
                    icon: Icons.photo_library_outlined,
                    label: '图库',
                    selected: _isFilterActive(null),
                    onTap: () => _navigateToFilters({}),
                  ),
                  _ApplePhotosNavRow(
                    dropKey: 'favourites',
                    zoneKeys: zoneKeys,
                    icon: Icons.favorite_border_rounded,
                    label: '个人收藏',
                    count: favourites.count > 0 ? favourites.count : null,
                    selected: _isFilterActive(FavouriteFilter.instance),
                    onTap: () => _navigateToFilters({FavouriteFilter.instance}),
                  ),
                  _ApplePhotosNavRow(
                    icon: Icons.south_west_rounded,
                    label: '最近保存',
                    selected: _isFilterActive(RecentlyAddedFilter.instance),
                    onTap: () => _navigateToFilters({RecentlyAddedFilter.instance}),
                  ),
                  _ApplePhotosNavRow(
                    icon: Icons.videocam_outlined,
                    label: '视频',
                    selected: _isFilterActive(MimeFilter.video),
                    onTap: () => _navigateToFilters({MimeFilter.video}),
                  ),
                  _ApplePhotosNavRow(
                    icon: Icons.gif_box_outlined,
                    label: '动图',
                    selected: _isFilterActive(TypeFilter.animated),
                    onTap: () => _navigateToFilters({TypeFilter.animated}),
                  ),
                  if (settings.enableBin)
                    _ApplePhotosNavRow(
                      dropKey: 'trash',
                      zoneKeys: zoneKeys,
                      icon: Icons.delete_outline_rounded,
                      label: '最近删除',
                      count: source.trashedEntries.isNotEmpty ? source.trashedEntries.length : null,
                      selected: _isFilterActive(TrashFilter.instance),
                      onTap: () => _navigateToFilters({TrashFilter.instance}),
                    ),
                ],

                const SizedBox(height: 18),

                // ---- 所有相簿 section ----
                Row(
                  children: [
                    Expanded(
                      child: _SectionDisclosureHeader(
                        title: '所有相簿',
                        expanded: _albumsExpanded,
                        textColor: dividerText,
                        onToggle: () => setState(() => _albumsExpanded = !_albumsExpanded),
                      ),
                    ),
                    if (folders.isNotEmpty)
                      _SmallIconAction(
                        icon: Icons.add_rounded,
                        tooltip: '新建相簿',
                        onTap: () => _showCreateAlbumDialog(context, parentFolder: folders.first),
                      ),
                  ],
                ),
                if (_albumsExpanded) ...[
                  ...topLevelAlbums.map((album) {
                    return _buildAlbumTreeNode(
                      context: context,
                      source: source,
                      album: album,
                      childrenMap: childrenMap,
                      depth: 0,
                    );
                  }),
                ],
              ],
            ),
          ),

          // Bottom utility bar (compact Apple Photos style)
          Container(height: 1, color: hairline),
          Container(
            height: 50,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _SmallIconAction(
                  icon: Icons.folder_open_outlined,
                  tooltip: '选择访问目录 (⌘O)',
                  onTap: () async {
                    if (await _folderManager.chooseSingleFolder()) {
                      await widget.onFoldersChanged();
                    }
                  },
                ),
                _SmallIconAction(
                  icon: Icons.refresh_rounded,
                  tooltip: '重新扫描图库 (⌘R)',
                  onTap: () => source.init(scope: CollectionSource.fullScope),
                ),
                _SmallIconAction(
                  icon: settings.themeBrightness == AvesThemeBrightness.light ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                  tooltip: '切换浅色 / 深色模式',
                  onTap: () {
                    settings.themeBrightness = settings.themeBrightness == AvesThemeBrightness.light
                        ? AvesThemeBrightness.dark
                        : AvesThemeBrightness.light;
                  },
                ),
                _SmallIconAction(
                  icon: Icons.settings_outlined,
                  tooltip: '设置',
                  onTap: () {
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
      },
    );
  }

  Widget _buildAlbumTreeNode({
    required BuildContext context,
    required CollectionSource source,
    required String album,
    required Map<String, List<String>> childrenMap,
    required int depth,
  }) {
    final children = childrenMap[album] ?? const <String>[];
    final hasChildren = children.isNotEmpty;
    final isExpanded = _expandedFolders.contains(album);
    final filter = StoredAlbumFilter(album, source.getStoredAlbumDisplayName(context, album));
    final coverEntry = source.coverEntry(filter);
    final code = 'album:$album';

    return Column(
      children: [
        _ApplePhotosAlbumRow(
          dropKey: code,
          zoneKeys: zoneKeys,
          label: p.basename(album),
          coverEntry: coverEntry,
          depth: depth,
          hasChildren: hasChildren,
          expanded: isExpanded,
          selected: _isFilterActive(filter),
          onToggleExpand: hasChildren
              ? () => setState(() {
                    if (isExpanded) {
                      _expandedFolders.remove(album);
                    } else {
                      _expandedFolders.add(album);
                    }
                  })
              : null,
          onTap: () => _navigateToFilters({filter}),
          onSecondaryTapUp: (details) => _showAlbumContextMenu(context, album, details.globalPosition),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: Column(
            children: [
        if (hasChildren && isExpanded)
          ...children.map((child) => _buildAlbumTreeNode(
                context: context,
                source: source,
                album: child,
                childrenMap: childrenMap,
                depth: depth + 1,
              )),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _showCreateAlbumDialog(BuildContext context, {required String parentFolder}) async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('新建相簿'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('将在 ${p.basename(parentFolder)} 下创建文件夹：', style: Theme.of(ctx).textTheme.bodySmall),
            const SizedBox(height: 10),
            TextField(
              controller: controller,
              autofocus: true,
              decoration: const InputDecoration(hintText: '输入相簿名称', border: OutlineInputBorder()),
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
      if (context.mounted) context.read<CollectionSource>().createStoredAlbum(newPath);
      setState(() {});
    } catch (_) {}
  }

  Future<void> _showAlbumContextMenu(BuildContext context, String albumPath, Offset globalPosition) async {
    final chosen = await showMacosContextMenu<String>(
      context: context,
      position: globalPosition,
      items: const [
        MacosMenuItem(value: 'new_sub', label: '新建子相簿...', icon: Icons.create_new_folder_outlined),
        MacosMenuItem(value: 'rename', label: '重命名相簿...', icon: Icons.drive_file_rename_outline_rounded),
        MacosMenuItem(value: 'finder', label: '在访达中显示', icon: Icons.folder_open_rounded),
        MacosMenuDivider(),
        MacosMenuItem(value: 'delete_empty', label: '删除空相簿', icon: Icons.delete_outline_rounded, destructive: true),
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
            title: const Text('重命名相簿'),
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
          try {
            await Directory(albumPath).rename(p.join(p.dirname(albumPath), newName));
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
            showMacosToast(context, '相簿不为空，无法直接删除', icon: Icons.warning_amber_rounded);
          }
        } catch (_) {}
    }
  }
}

class _SectionDisclosureHeader extends StatelessWidget {
  final String title;
  final bool expanded;
  final Color textColor;
  final VoidCallback onToggle;

  const _SectionDisclosureHeader({
    required this.title,
    required this.expanded,
    required this.textColor,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onToggle,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 4, 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: textColor,
                  letterSpacing: -0.05,
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                expanded ? Icons.keyboard_arrow_down_rounded : Icons.keyboard_arrow_right_rounded,
                size: 17,
                color: textColor.withValues(alpha: 0.8),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SmallIconAction extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _SmallIconAction({required this.icon, required this.tooltip, required this.onTap});

  @override
  State<_SmallIconAction> createState() => _SmallIconActionState();
}

class _SmallIconActionState extends State<_SmallIconAction> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: _hovered ? (isDark ? const Color(0x14FFFFFF) : const Color(0x0F000000)) : Colors.transparent,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Icon(widget.icon, size: 19, color: isDark ? const Color(0xFFD1D1D6) : const Color(0xFF424245)),
          ),
        ),
      ),
    );
  }
}

class _ApplePhotosNavRow extends StatefulWidget {
  final IconData icon;
  final String label;
  final int? count;
  final bool selected;
  final VoidCallback onTap;
  final String? dropKey;
  final Map<String, GlobalKey>? zoneKeys;

  const _ApplePhotosNavRow({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.count,
    this.dropKey,
    this.zoneKeys,
  });

  @override
  State<_ApplePhotosNavRow> createState() => _ApplePhotosNavRowState();
}

class _ApplePhotosNavRowState extends State<_ApplePhotosNavRow> {
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _registerDrop();
  }

  @override
  void dispose() {
    if (widget.dropKey != null) {
      MacosDesktopDragController.instance.unregisterDropTarget(widget.dropKey!);
    }
    super.dispose();
  }

  Future<void> _onDrop(List<AvesEntry> entries, bool copy) async {
    final st = context.findAncestorStateOfType<_DesktopSidebarState>();
    if (st == null) return;
    if (widget.dropKey == 'favourites') {
      await st._handleDropToFavourites(entries);
    } else if (widget.dropKey == 'trash') {
      await st._handleDropToTrash(entries);
    }
  }

  void _registerDrop() {
    final key = widget.dropKey;
    if (key == null || widget.zoneKeys == null) return;
    MacosDesktopDragController.instance.registerDropTarget(
      code: key,
      key: widget.zoneKeys!.putIfAbsent(key, () => GlobalKey()),
      onDrop: _onDrop,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dropKey = widget.dropKey;
    final dropHighlighted = dropKey != null && MacosDesktopDragController.instance.isHovered(dropKey);

    final blueIcon = isDark ? const Color(0xFF0A84FF) : const Color(0xFF007AFF);
    final bgColor = dropHighlighted
        ? blueIcon.withValues(alpha: 0.2)
        : widget.selected
            ? (isDark ? const Color(0xFF48484D) : const Color(0xFFE4E4E8))
            : _hovered
                ? (isDark ? const Color(0x12FFFFFF) : const Color(0x0A000000))
                : Colors.transparent;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 0.5),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            key: dropKey != null ? widget.zoneKeys?.putIfAbsent(dropKey, () => GlobalKey()) : null,
            duration: const Duration(milliseconds: 80),
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(6),
              border: dropHighlighted ? Border.all(color: blueIcon, width: 1.5) : null,
            ),
            child: Row(
              children: [
                Icon(widget.icon, size: 20, color: blueIcon),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w400,
                      color: isDark ? const Color(0xFFF5F5F7) : const Color(0xFF1D1D1F),
                    ),
                  ),
                ),
                if (dropHighlighted)
                  Text('移入', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: blueIcon))
                else if (widget.count != null)
                  Text(
                    '${widget.count}',
                    style: TextStyle(fontSize: 13, color: isDark ? const Color(0xFF98989D) : const Color(0xFF86868B)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ApplePhotosAlbumRow extends StatefulWidget {
  final String dropKey;
  final Map<String, GlobalKey> zoneKeys;
  final String label;
  final AvesEntry? coverEntry;
  final int depth;
  final bool hasChildren;
  final bool expanded;
  final bool selected;
  final VoidCallback? onToggleExpand;
  final VoidCallback onTap;
  final void Function(TapUpDetails) onSecondaryTapUp;

  const _ApplePhotosAlbumRow({
    required this.dropKey,
    required this.zoneKeys,
    required this.label,
    required this.coverEntry,
    required this.depth,
    required this.hasChildren,
    required this.expanded,
    required this.selected,
    required this.onToggleExpand,
    required this.onTap,
    required this.onSecondaryTapUp,
  });

  @override
  State<_ApplePhotosAlbumRow> createState() => _ApplePhotosAlbumRowState();
}

class _ApplePhotosAlbumRowState extends State<_ApplePhotosAlbumRow> {
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _registerDrop();
  }

  @override
  void didUpdateWidget(covariant _ApplePhotosAlbumRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dropKey != widget.dropKey) {
      MacosDesktopDragController.instance.unregisterDropTarget(oldWidget.dropKey);
      _registerDrop();
    }
  }

  @override
  void dispose() {
    MacosDesktopDragController.instance.unregisterDropTarget(widget.dropKey);
    super.dispose();
  }

  void _registerDrop() {
    final gk = widget.zoneKeys.putIfAbsent(widget.dropKey, () => GlobalKey());
    MacosDesktopDragController.instance.registerDropTarget(
      code: widget.dropKey,
      key: gk,
      onDrop: _onDrop,
    );
  }

  Future<void> _onDrop(List<AvesEntry> entries, bool copy) async {
    final st = context.findAncestorStateOfType<_DesktopSidebarState>();
    if (st == null) return;
    final albumPath = widget.dropKey.substring('album:'.length);
    await st._handleDropToAlbum(albumPath, entries, copy: copy);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final blueIcon = isDark ? const Color(0xFF0A84FF) : const Color(0xFF007AFF);
    final dropHighlighted = MacosDesktopDragController.instance.isHovered(widget.dropKey);
    final bgColor = dropHighlighted
        ? blueIcon.withValues(alpha: 0.2)
        : widget.selected
            ? (isDark ? const Color(0xFF48484D) : const Color(0xFFE4E4E8))
            : _hovered
                ? (isDark ? const Color(0x12FFFFFF) : const Color(0x0A000000))
                : Colors.transparent;

    final leftIndent = 10.0 + widget.depth * 22.0;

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
            key: widget.zoneKeys[widget.dropKey],
            duration: const Duration(milliseconds: 80),
            height: 46,
            padding: EdgeInsets.only(left: leftIndent, right: 10),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(6),
              border: dropHighlighted ? Border.all(color: blueIcon, width: 1.5) : null,
            ),
            child: Row(
              children: [
                // 28x28 album cover thumbnail (Apple Photos style)
                ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: SizedBox(
                    width: 34,
                    height: 34,
                    child: widget.coverEntry != null
                        ? ThumbnailImage(
                            entry: widget.coverEntry!,
                            extent: 28,
                            devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
                            isMosaic: false,
                            fit: BoxFit.cover,
                            showLoadingBackground: true,
                          )
                        : Container(
                            color: blueIcon.withValues(alpha: 0.14),
                            child: Icon(Icons.folder_outlined, size: 19, color: blueIcon),
                          ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w400,
                      color: isDark ? const Color(0xFFF5F5F7) : const Color(0xFF1D1D1F),
                    ),
                  ),
                ),
                if (dropHighlighted)
                  Text('移入', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: blueIcon))
                else if (widget.hasChildren)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onToggleExpand,
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(
                        widget.expanded ? Icons.keyboard_arrow_down_rounded : Icons.keyboard_arrow_right_rounded,
                        size: 17,
                        color: isDark ? const Color(0xFF98989D) : const Color(0xFF86868B),
                      ),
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
