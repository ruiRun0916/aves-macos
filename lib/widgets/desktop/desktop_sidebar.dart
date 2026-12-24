import 'dart:async';
import 'dart:io';

import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/favourites.dart';
import 'package:aves/model/filters/covered/stored_album.dart';
import 'package:aves/model/filters/favourite.dart';
import 'package:aves/model/filters/filters.dart';
import 'package:aves/model/filters/mime.dart';
import 'package:aves/model/filters/recent.dart';
import 'package:aves/model/filters/trash.dart';
import 'package:aves/model/filters/type.dart';
import 'package:aves/model/selection.dart';
import 'package:aves/model/settings/settings.dart';
import 'package:aves/model/source/album.dart';
import 'package:aves/model/source/collection_lens.dart';
import 'package:aves/model/source/collection_source.dart';
import 'package:aves/model/source/events.dart';
import 'package:aves/services/common/image_op_events.dart';
import 'package:aves/services/common/services.dart';
import 'package:aves/services/macos/macos_folder_manager.dart';
import 'package:aves/services/media/enums.dart';
import 'package:aves/widgets/common/thumbnail/image.dart';
import 'package:aves/widgets/desktop/macos_drag_controller.dart';
import 'package:aves/widgets/desktop/macos_ui.dart';
import 'package:aves_model/aves_model.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

/// Persistent Apple macOS 26 Photos sidebar:
/// - Navigates IN-PLACE via [onNavigateFilters] (zero route destruction or flicker)
/// - Subfolders are ALWAYS expanded by default (opt-out via static [_manuallyCollapsedFolders]),
///   so moving/copying/deleting/rescanning NEVER collapses open 2nd-level album trees!
/// - Subscribes directly to [CollectionSource.eventBus] so counts and covers update instantaneously
///   without clearing the database or rescanning the entire library.
/// - Native macOS 26 proportions: 242pt default width, 36pt rows, 14.5pt font, 19.5pt icons, 26x26 covers.
class DesktopSidebar extends StatefulWidget {
  final double width;
  final bool collapsed;
  final CollectionLens collection;
  final ValueChanged<Set<CollectionFilter>> onNavigateFilters;
  final Future<void> Function() onFoldersChanged;
  final VoidCallback onOpenSettings;

  const DesktopSidebar({
    super.key,
    this.width = 242.0,
    this.collapsed = false,
    required this.collection,
    required this.onNavigateFilters,
    required this.onFoldersChanged,
    required this.onOpenSettings,
  });

  /// Tracks ONLY folders explicitly collapsed by the user so moving photos or refreshing
  /// NEVER closes expanded 2nd-level album menus!
  static final Set<String> _manuallyCollapsedFolders = {};

  @override
  State<DesktopSidebar> createState() => _DesktopSidebarState();
}

class _DesktopSidebarState extends State<DesktopSidebar> {
  bool _pinnedExpanded = true;
  bool _albumsExpanded = true;

  final MacosFolderManager _folderManager = MacosFolderManager.instance;
  final Map<String, GlobalKey> _zoneKeys = {};
  final GlobalKey _sidebarRootKey = GlobalKey();
  final List<StreamSubscription> _sourceSubscriptions = [];

  @override
  void initState() {
    super.initState();
    _folderManager.addListener(_onChanged);
    _folderManager.init();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final source = context.read<CollectionSource>();
      _sourceSubscriptions.addAll([
        source.eventBus.on<EntryMovedEvent>().listen((_) => _onChanged()),
        source.eventBus.on<EntryAddedEvent>().listen((_) => _onChanged()),
        source.eventBus.on<EntryRemovedEvent>().listen((_) => _onChanged()),
        source.eventBus.on<EntryRefreshedEvent>().listen((_) => _onChanged()),
        source.eventBus.on<AlbumsChangedEvent>().listen((_) => _onChanged()),
      ]);
      MacosDesktopDragController.instance.setOnMoveCompleted(_onExternalMoveCompleted);
      MacosDesktopDragController.instance.setOnHoverChanged(_onDropHoverChanged);
      _syncSidebarEdge();
    });
  }

  @override
  void didUpdateWidget(covariant DesktopSidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.width != widget.width || oldWidget.collapsed != widget.collapsed) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncSidebarEdge());
    }
  }

  @override
  void dispose() {
    for (final sub in _sourceSubscriptions) {
      sub.cancel();
    }
    _sourceSubscriptions.clear();
    _folderManager.removeListener(_onChanged);
    MacosDesktopDragController.instance.setOnHoverChanged(() {});
    super.dispose();
  }

  void _syncSidebarEdge() {
    if (!mounted) return;
    MacosDesktopDragController.instance.sidebarRightEdge = widget.collapsed ? 0.0 : widget.width;
  }

  void _onDropHoverChanged() {
    if (mounted) setState(() {});
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  void _onExternalMoveCompleted() {
    if (mounted) setState(() {});
  }

  bool _isFilterActive(CollectionFilter? filter) {
    final active = widget.collection.visibleFilters;
    final hasTrash = widget.collection.filters.contains(TrashFilter.instance);
    if (filter == null) return active.isEmpty && !hasTrash;
    if (filter is TrashFilter) return hasTrash;
    return !hasTrash && active.length == 1 && active.contains(filter);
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
      // Update source in-place WITHOUT wiping DB or triggering full rescan — keeps
      // 2nd-level album tree 100% open, scroll position intact, and updates counts instantly!
      await source.updateAfterMove(
        todoEntries: toMove.toSet(),
        moveType: copy ? MoveType.copy : MoveType.move,
        destinationAlbums: {albumPath},
        movedOps: movedOps,
      );
      source.invalidateAlbumFilterSummary(directories: {albumPath});
      // Ensure parent folder stays expanded if it somehow was collapsed
      DesktopSidebar._manuallyCollapsedFolders.remove(p.dirname(albumPath));
      if (selection.isSelecting) selection.browse();
      if (context.mounted) {
        showMacosToast(
          context,
          '${copy ? "已复制" : "已移动"} ${movedOps.length} 张图片到「${p.basename(albumPath)}」',
          icon: Icons.drive_file_move_rounded,
        );
      }
      if (mounted) setState(() {});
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
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    final source = context.watch<CollectionSource>();
    final rawAlbums = source.rawAlbums.toList()..sort(source.compareAlbumsByName);
    final folders = _folderManager.folders;

    // Build parent -> children map for hierarchical album tree (Apple Photos style)
    final Set<String> albumSet = rawAlbums.toSet();
    final Map<String, List<String>> childrenMap = {};
    final List<String> topLevelAlbums = [];
    for (final album in rawAlbums) {
      final parent = p.dirname(album);
      if (albumSet.contains(parent)) {
        childrenMap.putIfAbsent(parent, () => []).add(album);
      } else {
        topLevelAlbums.add(album);
      }
    }

    // Count items per album efficiently for live badges
    final Map<String, int> albumCounts = {};
    for (final entry in source.visibleEntries) {
      final dir = entry.directory;
      if (dir != null) {
        albumCounts[dir] = (albumCounts[dir] ?? 0) + 1;
      }
    }

    return Container(
      key: _sidebarRootKey,
      width: widget.width,
      color: palette.sidebarBg,
      child: Column(
        children: [
          // Unified 58pt titlebar region (traffic lights on left, circular sidebar button on right)
          const MacosWindowDragArea(
            child: SizedBox(height: 58, width: double.infinity),
          ),

          Expanded(
            child: ListenableBuilder(
              listenable: Listenable.merge([widget.collection, favourites]),
              builder: (context, _) {
                return ListView(
                  padding: const EdgeInsets.fromLTRB(10, 2, 10, 14),
                  children: [
                    // ---- Top Primary Destinations ----
                    _SidebarNavRow(
                      icon: Icons.photo_library_outlined,
                      label: '图库',
                      count: source.visibleEntries.isNotEmpty ? source.visibleEntries.length : null,
                      selected: _isFilterActive(null),
                      onTap: () => widget.onNavigateFilters({}),
                    ),
                    _SidebarNavRow(
                      icon: Icons.schedule_rounded,
                      label: '最近保存',
                      selected: _isFilterActive(RecentlyAddedFilter.instance),
                      onTap: () => widget.onNavigateFilters({RecentlyAddedFilter.instance}),
                    ),

                    const SizedBox(height: 14),

                    // ---- 固定 section ----
                    _SectionHeaderRow(
                      title: '固定',
                      expanded: _pinnedExpanded,
                      onToggle: () => setState(() => _pinnedExpanded = !_pinnedExpanded),
                    ),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: _pinnedExpanded
                          ? Column(
                              children: [
                                _SidebarNavRow(
                                  dropKey: 'favourites',
                                  zoneKeys: _zoneKeys,
                                  icon: Icons.favorite_border_rounded,
                                  label: '个人收藏',
                                  count: favourites.count > 0 ? favourites.count : null,
                                  selected: _isFilterActive(FavouriteFilter.instance),
                                  onTap: () => widget.onNavigateFilters({FavouriteFilter.instance}),
                                ),
                                _SidebarNavRow(
                                  icon: Icons.videocam_outlined,
                                  label: '视频',
                                  selected: _isFilterActive(MimeFilter.video),
                                  onTap: () => widget.onNavigateFilters({MimeFilter.video}),
                                ),
                                _SidebarNavRow(
                                  icon: Icons.gif_box_outlined,
                                  label: '动图',
                                  selected: _isFilterActive(TypeFilter.animated),
                                  onTap: () => widget.onNavigateFilters({TypeFilter.animated}),
                                ),
                                if (settings.enableBin)
                                  _SidebarNavRow(
                                    dropKey: 'trash',
                                    zoneKeys: _zoneKeys,
                                    icon: Icons.delete_outline_rounded,
                                    label: '最近删除',
                                    count: source.trashedEntries.isNotEmpty ? source.trashedEntries.length : null,
                                    selected: _isFilterActive(TrashFilter.instance),
                                    onTap: () => widget.onNavigateFilters({TrashFilter.instance}),
                                  ),
                              ],
                            )
                          : const SizedBox.shrink(),
                    ),

                    const SizedBox(height: 14),

                    // ---- 相簿 section ----
                    Row(
                      children: [
                        Expanded(
                          child: _SectionHeaderRow(
                            title: '相簿',
                            expanded: _albumsExpanded,
                            onToggle: () => setState(() => _albumsExpanded = !_albumsExpanded),
                          ),
                        ),
                        if (folders.isNotEmpty)
                          _UtilityIconButton(
                            icon: Icons.add_rounded,
                            tooltip: '新建相簿',
                            size: 28,
                            iconSize: 19,
                            onTap: () => _showCreateAlbumDialog(context, parentFolder: folders.first),
                          ),
                      ],
                    ),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: _albumsExpanded
                          ? Column(
                              children: topLevelAlbums.map((album) {
                                return _buildAlbumTreeNode(
                                  context: context,
                                  source: source,
                                  album: album,
                                  childrenMap: childrenMap,
                                  albumCounts: albumCounts,
                                  depth: 0,
                                );
                              }).toList(),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                );
              },
            ),
          ),

          // ---- Bottom Utility Strip (comfortable 46pt) ----
          Container(height: 0.75, color: palette.divider),
          Container(
            height: 46,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _UtilityIconButton(
                  icon: Icons.folder_open_outlined,
                  tooltip: '选择图片文件夹 (⌘O)',
                  onTap: () async {
                    if (await _folderManager.chooseSingleFolder()) {
                      await widget.onFoldersChanged();
                    }
                  },
                ),
                _UtilityIconButton(
                  icon: Icons.refresh_rounded,
                  tooltip: '重新扫描图库 (⌘R)',
                  onTap: () => source.init(scope: CollectionSource.fullScope),
                ),
                Selector<Settings, AvesThemeBrightness>(
                  selector: (_, s) => s.themeBrightness,
                  builder: (_, brightness, _) => _UtilityIconButton(
                    icon: brightness == AvesThemeBrightness.light
                        ? Icons.light_mode_outlined
                        : Icons.dark_mode_outlined,
                    tooltip: '切换浅色 / 深色外观',
                    onTap: () {
                      settings.themeBrightness = brightness == AvesThemeBrightness.light
                          ? AvesThemeBrightness.dark
                          : AvesThemeBrightness.light;
                    },
                  ),
                ),
                _UtilityIconButton(
                  icon: Icons.settings_outlined,
                  tooltip: '设置 (⌘,)',
                  onTap: widget.onOpenSettings,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAlbumTreeNode({
    required BuildContext context,
    required CollectionSource source,
    required String album,
    required Map<String, List<String>> childrenMap,
    required Map<String, int> albumCounts,
    required int depth,
  }) {
    final children = childrenMap[album] ?? const <String>[];
    final hasChildren = children.isNotEmpty;
    // ALWAYS expanded by default unless explicitly collapsed by the user!
    final isExpanded = !DesktopSidebar._manuallyCollapsedFolders.contains(album);
    final filter = StoredAlbumFilter(album, source.getStoredAlbumDisplayName(context, album));
    final coverEntry = source.coverEntry(filter);
    final count = albumCounts[album];
    final code = 'album:$album';

    return Column(
      children: [
        _SidebarAlbumRow(
          dropKey: code,
          zoneKeys: _zoneKeys,
          label: p.basename(album),
          coverEntry: coverEntry,
          count: count,
          depth: depth,
          hasChildren: hasChildren,
          expanded: isExpanded,
          selected: _isFilterActive(filter),
          onToggleExpand: hasChildren
              ? () => setState(() {
                    if (isExpanded) {
                      DesktopSidebar._manuallyCollapsedFolders.add(album);
                    } else {
                      DesktopSidebar._manuallyCollapsedFolders.remove(album);
                    }
                  })
              : null,
          onTap: () => widget.onNavigateFilters({filter}),
          onSecondaryTapUp: (details) => _showAlbumContextMenu(context, album, details.globalPosition),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: (hasChildren && isExpanded)
              ? Column(
                  children: children
                      .map((child) => _buildAlbumTreeNode(
                            context: context,
                            source: source,
                            album: child,
                            childrenMap: childrenMap,
                            albumCounts: albumCounts,
                            depth: depth + 1,
                          ))
                      .toList(),
                )
              : const SizedBox.shrink(),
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
            Text('将在「${p.basename(parentFolder)}」下创建文件夹：', style: Theme.of(ctx).textTheme.bodySmall),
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
      if (context.mounted) {
        context.read<CollectionSource>().createStoredAlbum(newPath);
        DesktopSidebar._manuallyCollapsedFolders.remove(parentFolder);
        showMacosToast(context, '已创建相簿「$name」', icon: Icons.create_new_folder_rounded);
      }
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

class _SectionHeaderRow extends StatelessWidget {
  final String title;
  final bool expanded;
  final VoidCallback onToggle;

  const _SectionHeaderRow({
    required this.title,
    required this.expanded,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onToggle,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 4, 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: palette.secondaryText,
                  letterSpacing: 0.1,
                ),
              ),
              const SizedBox(width: 3),
              Icon(
                expanded ? Icons.keyboard_arrow_down_rounded : Icons.keyboard_arrow_right_rounded,
                size: 16,
                color: palette.secondaryText.withValues(alpha: 0.78),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UtilityIconButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final double size;
  final double iconSize;

  const _UtilityIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.size = 34,
    this.iconSize = 19.5,
  });

  @override
  State<_UtilityIconButton> createState() => _UtilityIconButtonState();
}

class _UtilityIconButtonState extends State<_UtilityIconButton> {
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
            duration: const Duration(milliseconds: 100),
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(
              color: _hovered ? palette.controlHover : Colors.transparent,
              borderRadius: BorderRadius.circular(7),
            ),
            child: Icon(
              widget.icon,
              size: widget.iconSize,
              color: _hovered ? palette.primaryText : palette.secondaryText,
            ),
          ),
        ),
      ),
    );
  }
}

class _SidebarNavRow extends StatefulWidget {
  final IconData icon;
  final String label;
  final int? count;
  final bool selected;
  final VoidCallback onTap;
  final String? dropKey;
  final Map<String, GlobalKey>? zoneKeys;

  const _SidebarNavRow({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.count,
    this.dropKey,
    this.zoneKeys,
  });

  @override
  State<_SidebarNavRow> createState() => _SidebarNavRowState();
}

class _SidebarNavRowState extends State<_SidebarNavRow> {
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
    final palette = MacosPalette.of(context);
    final dropKey = widget.dropKey;
    final dropHighlighted = dropKey != null && MacosDesktopDragController.instance.isHovered(dropKey);

    final bgColor = dropHighlighted
        ? palette.accent.withValues(alpha: 0.18)
        : widget.selected
            ? palette.sidebarSelectedBg
            : _hovered
                ? palette.controlHover
                : Colors.transparent;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            key: dropKey != null ? widget.zoneKeys?.putIfAbsent(dropKey, () => GlobalKey()) : null,
            duration: const Duration(milliseconds: 110),
            curve: Curves.easeOutCubic,
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(8),
              border: dropHighlighted ? Border.all(color: palette.accent, width: 1.6) : null,
            ),
            child: Row(
              children: [
                Icon(widget.icon, size: 19.5, color: palette.accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: widget.selected ? FontWeight.w500 : FontWeight.w400,
                      color: palette.primaryText,
                    ),
                  ),
                ),
                if (dropHighlighted)
                  Text(
                    '移入',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: palette.accent),
                  )
                else if (widget.count != null)
                  Text(
                    '${widget.count}',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: palette.secondaryText,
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

class _SidebarAlbumRow extends StatefulWidget {
  final String dropKey;
  final Map<String, GlobalKey> zoneKeys;
  final String label;
  final AvesEntry? coverEntry;
  final int? count;
  final int depth;
  final bool hasChildren;
  final bool expanded;
  final bool selected;
  final VoidCallback? onToggleExpand;
  final VoidCallback onTap;
  final void Function(TapUpDetails) onSecondaryTapUp;

  const _SidebarAlbumRow({
    required this.dropKey,
    required this.zoneKeys,
    required this.label,
    required this.coverEntry,
    required this.count,
    required this.depth,
    required this.hasChildren,
    required this.expanded,
    required this.selected,
    required this.onToggleExpand,
    required this.onTap,
    required this.onSecondaryTapUp,
  });

  @override
  State<_SidebarAlbumRow> createState() => _SidebarAlbumRowState();
}

class _SidebarAlbumRowState extends State<_SidebarAlbumRow> {
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _registerDrop();
  }

  @override
  void didUpdateWidget(covariant _SidebarAlbumRow oldWidget) {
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
    final palette = MacosPalette.of(context);
    final dropHighlighted = MacosDesktopDragController.instance.isHovered(widget.dropKey);
    final isCopy = MacosDesktopDragController.instance.isCopyMode;

    final bgColor = dropHighlighted
        ? palette.accent.withValues(alpha: 0.18)
        : widget.selected
            ? palette.sidebarSelectedBg
            : _hovered
                ? palette.controlHover
                : Colors.transparent;

    final indent = 8.0 + widget.depth * 16.0;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onSecondaryTapUp: widget.onSecondaryTapUp,
          child: AnimatedContainer(
            key: widget.zoneKeys.putIfAbsent(widget.dropKey, () => GlobalKey()),
            duration: const Duration(milliseconds: 110),
            curve: Curves.easeOutCubic,
            height: 36,
            padding: EdgeInsets.only(left: indent, right: 10),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(8),
              border: dropHighlighted ? Border.all(color: palette.accent, width: 1.6) : null,
            ),
            child: Row(
              children: [
                if (widget.hasChildren)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onToggleExpand,
                    child: SizedBox(
                      width: 18,
                      height: 28,
                      child: Icon(
                        widget.expanded ? Icons.keyboard_arrow_down_rounded : Icons.keyboard_arrow_right_rounded,
                        size: 17,
                        color: palette.secondaryText,
                      ),
                    ),
                  )
                else
                  const SizedBox(width: 4),
                const SizedBox(width: 2),
                // Real rounded-square album cover thumbnail (26x26 matching macOS Photos)
                if (widget.coverEntry != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(5.5),
                    child: SizedBox(
                      width: 26,
                      height: 26,
                      child: ThumbnailImage(
                        entry: widget.coverEntry!,
                        extent: 52,
                        devicePixelRatio: 2,
                        isMosaic: false,
                        fit: BoxFit.cover,
                      ),
                    ),
                  )
                else
                  Icon(Icons.folder_outlined, size: 19.5, color: palette.accent),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: widget.selected ? FontWeight.w500 : FontWeight.w400,
                      color: palette.primaryText,
                    ),
                  ),
                ),
                if (dropHighlighted)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: isCopy ? const Color(0xFF34C759) : palette.accent,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Text(
                      isCopy ? '+ 复制' : '移入',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.white),
                    ),
                  )
                else if (widget.count != null && widget.count! > 0)
                  Text(
                    '${widget.count}',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: palette.secondaryText,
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
