import 'package:aves/model/settings/settings.dart';
import 'package:aves/model/source/collection_source.dart';
import 'package:aves/services/common/services.dart';
import 'package:aves/services/macos/macos_folder_manager.dart';
import 'package:aves/widgets/desktop/macos_ui.dart';
import 'package:aves/widgets/settings/common/tiles/sub_page.dart';
import 'package:aves/widgets/settings/settings_definition.dart';
import 'package:aves/widgets/settings/settings_page.dart';
import 'package:aves_model/aves_model.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

class _SubPageEntry {
  final String title;
  final String routeName;
  final WidgetBuilder builder;

  const _SubPageEntry({
    required this.title,
    required this.routeName,
    required this.builder,
  });
}

class SettingsDesktopPage extends StatefulWidget {
  const SettingsDesktopPage({super.key});

  @override
  State<SettingsDesktopPage> createState() => _SettingsDesktopPageState();
}

class _SettingsDesktopPageState extends State<SettingsDesktopPage> {
  static const String _foldersKey = '__macos_folders__';
  static const double _defaultSidebarWidth = 224.0;

  String _selectedKey = _foldersKey;
  double _sidebarWidth = _defaultSidebarWidth;
  final List<_SubPageEntry> _subPageStack = [];
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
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
    _searchController.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  void _selectCategory(String key) {
    setState(() {
      _selectedKey = key;
      _subPageStack.clear();
    });
  }

  void _openInlineSubPage(String title, String routeName, WidgetBuilder builder) {
    setState(() {
      _subPageStack.add(_SubPageEntry(title: title, routeName: routeName, builder: builder));
    });
  }

  void _popInlineSubPage() {
    if (_subPageStack.isEmpty) return;
    setState(() => _subPageStack.removeLast());
  }

  Future<void> _reloadLibrary() async {
    final source = context.read<CollectionSource>();
    await localMediaDb.clearEntries();
    source.clearEntries();
    await source.init(scope: CollectionSource.fullScope);
  }

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    final sections = SettingsPage.sections;
    final selectedSection = sections.where((s) => s.key == _selectedKey).firstOrNull;
    final activeSubPage = _subPageStack.isNotEmpty ? _subPageStack.last : null;

    return Scaffold(
      backgroundColor: palette.canvasBg,
      body: Column(
        children: [
          // Desktop Top Bar
          Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: palette.toolbarBg,
              border: Border(bottom: BorderSide(color: palette.divider)),
            ),
            child: Row(
              children: [
                MacosToolbarButton(
                  icon: Icons.chevron_left_rounded,
                  label: _subPageStack.isNotEmpty ? '返回上一级' : '返回图库',
                  onPressed: () {
                    if (_subPageStack.isNotEmpty) {
                      _popInlineSubPage();
                    } else {
                      Navigator.maybeOf(context)?.pop();
                    }
                  },
                ),
                const SizedBox(width: 12),
                Text(
                  activeSubPage != null
                      ? '${selectedSection?.title(context) ?? "设置"}  /  ${activeSubPage.title}'
                      : '设置',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: palette.primaryText),
                ),
                const Spacer(),
                if (activeSubPage == null)
                  SizedBox(
                    width: 200,
                    height: 28,
                    child: TextField(
                      controller: _searchController,
                      onChanged: (v) => setState(() => _searchQuery = v.trim().toLowerCase()),
                      style: TextStyle(fontSize: 12, color: palette.primaryText),
                      decoration: InputDecoration(
                        hintText: '筛选设置项...',
                        hintStyle: TextStyle(fontSize: 11.5, color: palette.secondaryText),
                        prefixIcon: Icon(Icons.search_rounded, size: 14, color: palette.secondaryText),
                        prefixIconConstraints: const BoxConstraints(minWidth: 28, maxWidth: 28),
                        suffixIcon: _searchQuery.isNotEmpty
                            ? GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  _searchController.clear();
                                  setState(() => _searchQuery = '');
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
              ],
            ),
          ),

          // Master-Detail 2-Column Body with Resizable Sidebar
          Expanded(
            child: Stack(
              children: [
                Row(
                  children: [
                    Container(
                      width: _sidebarWidth,
                      color: palette.sidebarBg,
                      child: ListView(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                        children: [
                          _categoryTile(
                            context: context,
                            icon: const Icon(Icons.folder_open_rounded, size: 16),
                            title: '文件夹与图库',
                            selected: _selectedKey == _foldersKey,
                            onTap: () => _selectCategory(_foldersKey),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
                            child: Container(height: 1, color: palette.divider),
                          ),
                          ...sections.map((section) {
                            final isSelected = _selectedKey == section.key;
                            return _categoryTile(
                              context: context,
                              icon: Transform.scale(scale: 0.78, child: section.icon(context)),
                              title: section.title(context),
                              selected: isSelected,
                              onTap: () => _selectCategory(section.key),
                            );
                          }),
                        ],
                      ),
                    ),
                    Container(width: 1, color: palette.divider),

                    // Right Content Panel with inline DesktopSettingsNavScope
                    Expanded(
                      child: DesktopSettingsNavScope(
                        openSubPage: _openInlineSubPage,
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 110),
                          transitionBuilder: (child, anim) => FadeTransition(opacity: anim, child: child),
                          child: activeSubPage != null
                              ? KeyedSubtree(
                                  key: ValueKey('sub:${activeSubPage.routeName}:${_subPageStack.length}'),
                                  child: _buildInlineSubPageWrapper(context, activeSubPage),
                                )
                              : Align(
                                  key: ValueKey('root:$_selectedKey'),
                                  alignment: Alignment.topCenter,
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(maxWidth: 760),
                                    child: _selectedKey == _foldersKey || selectedSection == null
                                        ? _buildFoldersPanel(context)
                                        : _buildSectionPanel(context, selectedSection),
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ],
                ),
                Positioned(
                  left: _sidebarWidth - 4,
                  top: 0,
                  bottom: 0,
                  width: 9,
                  child: MacosSplitResizer(
                    onDragDelta: (dx) {
                      setState(() {
                        _sidebarWidth = (_sidebarWidth + dx).clamp(176.0, 340.0);
                      });
                    },
                    onReset: () => setState(() => _sidebarWidth = _defaultSidebarWidth),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInlineSubPageWrapper(BuildContext context, _SubPageEntry entry) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      children: [
        // Breadcrumb bar inside right panel for instant 1-click return
        Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          decoration: BoxDecoration(
            color: cs.surface,
            border: Border(bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.35))),
          ),
          child: Row(
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: _popInlineSubPage,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.chevron_left_rounded, size: 18, color: cs.primary),
                      Text(
                        '返回上一级',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: cs.primary),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text('/', style: TextStyle(color: cs.onSurfaceVariant)),
              const SizedBox(width: 8),
              Text(
                entry.title,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: cs.onSurface),
              ),
            ],
          ),
        ),
        // Embedded sub-page content (no full-screen push!)
        Expanded(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: Builder(builder: entry.builder),
            ),
          ),
        ),
      ],
    );
  }

  Widget _categoryTile({
    required BuildContext context,
    required Widget icon,
    required String title,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: selected ? cs.primaryContainer.withValues(alpha: 0.72) : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                IconTheme(
                  data: IconThemeData(color: selected ? cs.primary : cs.onSurfaceVariant),
                  child: SizedBox(width: 24, height: 24, child: Center(child: icon)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                      color: selected ? cs.onPrimaryContainer : cs.onSurface,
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

  Widget _buildFoldersPanel(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final folders = _folderManager.folders;

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          '文件夹与图库',
          style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          'Aves 只会扫描并显示下方列出的文件夹，不会混入桌面或下载目录里的无关图片。',
          style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 18),
        Container(
          decoration: BoxDecoration(
            color: cs.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.45)),
          ),
          child: Column(
            children: [
              if (folders.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    '尚未选择任何文件夹，点击下方按钮添加。',
                    style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                  ),
                )
              else
                ...folders.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final path = entry.value;
                  return Column(
                    children: [
                      if (idx > 0) Divider(height: 1, color: cs.outlineVariant.withValues(alpha: 0.35)),
                      ListTile(
                        leading: Icon(Icons.folder_rounded, color: cs.primary),
                        title: Text(p.basename(path), style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text(path, style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Tooltip(
                              message: '在访达中打开',
                              child: IconButton(
                                icon: const Icon(Icons.launch_rounded, size: 18),
                                onPressed: () => appService.open(path, 'inode/directory', forceChooser: false),
                              ),
                            ),
                            Tooltip(
                              message: '移除此文件夹',
                              child: IconButton(
                                icon: Icon(Icons.delete_outline_rounded, size: 18, color: cs.error),
                                onPressed: () async {
                                  await _folderManager.removeFolder(path);
                                  await _reloadLibrary();
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                }),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            FilledButton.icon(
              onPressed: () async {
                if (await _folderManager.chooseSingleFolder()) {
                  await _reloadLibrary();
                }
              },
              icon: const Icon(Icons.folder_open_rounded, size: 16),
              label: const Text('仅访问指定文件夹'),
            ),
            const SizedBox(width: 10),
            FilledButton.tonalIcon(
              onPressed: () async {
                if (await _folderManager.addFolder()) {
                  await _reloadLibrary();
                }
              },
              icon: const Icon(Icons.add_rounded, size: 16),
              label: const Text('追加文件夹'),
            ),
            const Spacer(),
            TextButton.icon(
              onPressed: () async => _reloadLibrary(),
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('重新扫描'),
            ),
          ],
        ),
        const SizedBox(height: 28),
        Text(
          '外观快速切换',
          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        Selector<Settings, AvesThemeBrightness>(
          selector: (_, s) => s.themeBrightness,
          builder: (context, current, _) {
            return Align(
              alignment: Alignment.centerLeft,
              child: MacosSegmentedControl<AvesThemeBrightness>(
                segments: const [
                  MacosSegment(value: AvesThemeBrightness.light, icon: Icons.light_mode_rounded, label: '浅色'),
                  MacosSegment(value: AvesThemeBrightness.dark, icon: Icons.dark_mode_rounded, label: '深色'),
                  MacosSegment(value: AvesThemeBrightness.black, icon: Icons.nights_stay_rounded, label: '纯黑'),
                  MacosSegment(value: AvesThemeBrightness.system, icon: Icons.brightness_auto_rounded, label: '跟随系统'),
                ],
                selected: current,
                onChanged: (brightness) => settings.themeBrightness = brightness,
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildSectionPanel(BuildContext context, SettingsSection section) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return FutureBuilder<List<SettingsTile>>(
      future: section.tiles(context),
      builder: (context, snapshot) {
        final allTiles = snapshot.data ?? const [];
        final tiles = _searchQuery.isEmpty
            ? allTiles
            : allTiles.where((t) => t.title(context).toLowerCase().contains(_searchQuery)).toList();

        return ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Row(
              children: [
                section.icon(context),
                const SizedBox(width: 12),
                Text(
                  section.title(context),
                  style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Container(
              decoration: BoxDecoration(
                color: cs.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.45)),
              ),
              child: tiles.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        snapshot.connectionState == ConnectionState.waiting ? '加载中...' : '没有匹配的设置项',
                        style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    )
                  : Column(
                      children: tiles.asMap().entries.map((entry) {
                        final idx = entry.key;
                        final tile = entry.value;
                        return Column(
                          children: [
                            if (idx > 0) Divider(height: 1, color: cs.outlineVariant.withValues(alpha: 0.35)),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                              child: tile.build(context),
                            ),
                          ],
                        );
                      }).toList(),
                    ),
            ),
          ],
        );
      },
    );
  }
}
