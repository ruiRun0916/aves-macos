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

  const _SubPageEntry({required this.title, required this.routeName, required this.builder});
}

class _SettingsCategoryMeta {
  final String key;
  final String title;
  final IconData icon;
  final Color badgeColor;
  final SettingsSection? section;

  const _SettingsCategoryMeta({
    required this.key,
    required this.title,
    required this.icon,
    required this.badgeColor,
    this.section,
  });
}

/// Complete ground-up rebuild of desktop settings modeled after macOS System Settings:
/// - Colorful rounded-square icon badges in left translucent sidebar
/// - In-sidebar pill search field (filters ALL settings across sections when typed!)
/// - Neutral gray canvas with white grouped rounded cards and hairline separators
/// - Native System Settings inline drill-down (2nd/3rd-level pages slide in-place, sidebar never disappears)
class SettingsDesktopPage extends StatefulWidget {
  const SettingsDesktopPage({super.key});

  @override
  State<SettingsDesktopPage> createState() => _SettingsDesktopPageState();
}

class _SettingsDesktopPageState extends State<SettingsDesktopPage> {
  static const String _foldersKey = '__macos_folders__';
  static const double _defaultSidebarWidth = 228.0;

  final TextEditingController _searchController = TextEditingController();
  final MacosFolderManager _folderManager = MacosFolderManager.instance;
  final List<_SubPageEntry> _subPageStack = [];

  String _selectedKey = _foldersKey;
  double _sidebarWidth = _defaultSidebarWidth;
  String _searchQuery = '';
  List<_SettingsCategoryMeta>? _cachedMeta;

  @override
  void initState() {
    super.initState();
    _folderManager.addListener(_onFoldersChanged);
    _folderManager.init();
  }

  @override
  void dispose() {
    _folderManager.removeListener(_onFoldersChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _onFoldersChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _reloadLibrary() async {
    final source = context.read<CollectionSource>();
    await localMediaDb.clearEntries();
    source.clearEntries();
    await source.init(scope: CollectionSource.fullScope);
  }

  List<_SettingsCategoryMeta> _categories(BuildContext context) {
    final sections = SettingsPage.sections;
    final badgeColors = [
      const Color(0xFF007AFF), // blue
      const Color(0xFFFF9500), // orange
      const Color(0xFFAF52DE), // purple
      const Color(0xFFFF2D55), // pink
      const Color(0xFF5856D6), // indigo
      const Color(0xFF30B0C7), // teal
      const Color(0xFF34C759), // green
      const Color(0xFF8E8E93), // gray
    ];
    final icons = [
      Icons.home_outlined,
      Icons.grid_view_rounded,
      Icons.photo_outlined,
      Icons.play_circle_outline_rounded,
      Icons.lock_outline_rounded,
      Icons.accessibility_new_rounded,
      Icons.desktop_mac_outlined,
      Icons.language_rounded,
    ];
    final list = <_SettingsCategoryMeta>[
      const _SettingsCategoryMeta(
        key: _foldersKey,
        title: '文件夹与相簿',
        icon: Icons.folder_rounded,
        badgeColor: Color(0xFF007AFF),
      ),
    ];
    for (var i = 0; i < sections.length; i++) {
      list.add(_SettingsCategoryMeta(
        key: sections[i].key,
        title: sections[i].title(context),
        icon: icons[i % icons.length],
        badgeColor: badgeColors[i % badgeColors.length],
        section: sections[i],
      ));
    }
    return list;
  }

  void _selectCategory(String key) {
    setState(() {
      _selectedKey = key;
      _subPageStack.clear();
      _searchQuery = '';
      _searchController.clear();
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

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    final isDark = palette.isDark;
    final canvasColor = isDark ? const Color(0xFF1E1E21) : const Color(0xFFF2F2F7);
    final sidebarColor = isDark ? const Color(0xFF262629) : const Color(0xFFEBEBEF);
    final categories = _categories(context);
    final selectedMeta = categories.firstWhere((m) => m.key == _selectedKey, orElse: () => categories.first);
    final activeSubPage = _subPageStack.isNotEmpty ? _subPageStack.last : null;

    return Scaffold(
      backgroundColor: canvasColor,
      body: Stack(
        children: [
          Row(
            children: [
              // ---- System Settings Left Sidebar ----
              Container(
                width: _sidebarWidth,
                color: sidebarColor,
                child: Column(
                  children: [
                    // Space for native traffic lights (x: 14..66, y: 14..32)
                    const SizedBox(height: 40),

                    // Pill search field inside sidebar (exact System Settings pattern)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: SizedBox(
                        height: 28,
                        child: TextField(
                          controller: _searchController,
                          onChanged: (v) => setState(() => _searchQuery = v.trim().toLowerCase()),
                          style: TextStyle(fontSize: 12.5, color: palette.primaryText),
                          decoration: InputDecoration(
                            hintText: '搜索',
                            hintStyle: TextStyle(fontSize: 12.5, color: palette.secondaryText),
                            prefixIcon: Icon(Icons.search_rounded, size: 14, color: palette.secondaryText),
                            prefixIconConstraints: const BoxConstraints(minWidth: 28, maxWidth: 28),
                            suffixIcon: _searchQuery.isNotEmpty
                                ? GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => setState(() {
                                      _searchController.clear();
                                      _searchQuery = '';
                                    }),
                                    child: Icon(Icons.cancel_rounded, size: 14, color: palette.secondaryText),
                                  )
                                : null,
                            suffixIconConstraints: const BoxConstraints(minWidth: 24, maxWidth: 24),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(vertical: 5),
                            filled: true,
                            fillColor: isDark ? const Color(0xFF38383D) : Colors.white,
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide(color: palette.divider, width: 0.8),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide(color: palette.accent, width: 1.5),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),

                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        children: categories.map((meta) {
                          final selected = _selectedKey == meta.key && _searchQuery.isEmpty;
                          return _SystemSettingsSidebarRow(
                            meta: meta,
                            selected: selected,
                            onTap: () => _selectCategory(meta.key),
                          );
                        }).toList(),
                      ),
                    ),

                    // Bottom utility footer inside sidebar
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      child: Row(
                        children: [
                          MacosToolbarButton(
                            icon: Icons.brightness_6_outlined,
                            tooltip: '切换浅色 / 深色外观',
                            onPressed: () {
                              settings.themeBrightness = settings.themeBrightness == AvesThemeBrightness.light
                                  ? AvesThemeBrightness.dark
                                  : AvesThemeBrightness.light;
                            },
                          ),
                          const Spacer(),
                          Text(
                            'Aves for Mac',
                            style: TextStyle(fontSize: 11, color: palette.secondaryText),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Vertical hairline separator
              Container(width: 0.5, color: palette.divider),

              // ---- Right Content Panel ----
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Top header bar with back button aligned safely to the right of traffic lights
                    Container(
                      height: 54,
                      padding: const EdgeInsets.only(left: 20, right: 20, top: 10),
                      child: Row(
                        children: [
                          _CircleBackButton(
                            palette: palette,
                            onTap: () {
                              if (_subPageStack.isNotEmpty) {
                                _popInlineSubPage();
                              } else {
                                Navigator.maybeOf(context)?.pop();
                              }
                            },
                            tooltip: _subPageStack.isNotEmpty ? '返回上一级' : '返回图库 (Esc)',
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              activeSubPage?.title ?? (_searchQuery.isNotEmpty ? '搜索：${_searchController.text}' : selectedMeta.title),
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: palette.primaryText),
                            ),
                          ),
                          // Appearance segmented control quick access
                          if (activeSubPage == null && _searchQuery.isEmpty) _buildAppearanceSegment(palette),
                        ],
                      ),
                    ),

                    // Content body with smooth System Settings inline slide/fade
                    Expanded(
                      child: DesktopSettingsNavScope(
                        openSubPage: _openInlineSubPage,
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 280),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          transitionBuilder: (child, anim) {
                            return FadeTransition(
                              opacity: anim,
                              child: SlideTransition(
                                position: Tween<Offset>(begin: const Offset(0.02, 0), end: Offset.zero).animate(anim),
                                child: child,
                              ),
                            );
                          },
                          child: activeSubPage != null
                              ? _buildInlineSubPage(context, activeSubPage)
                              : _searchQuery.isNotEmpty
                                  ? _buildGlobalSearchResults(context, categories, palette)
                                  : (_selectedKey == _foldersKey || selectedMeta.section == null
                                      ? _buildFoldersPanel(context, palette)
                                      : _buildSectionPanel(context, selectedMeta.section!, palette)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          // Draggable divider to resize settings sidebar
          Positioned(
            left: _sidebarWidth - 4,
            top: 0,
            bottom: 0,
            width: 9,
            child: MacosSplitResizer(
              onDragDelta: (dx) => setState(() => _sidebarWidth = (_sidebarWidth + dx).clamp(190.0, 320.0)),
              onReset: () => setState(() => _sidebarWidth = _defaultSidebarWidth),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAppearanceSegment(MacosPalette palette) {
    return Selector<Settings, AvesThemeBrightness>(
      selector: (_, s) => s.themeBrightness,
      builder: (context, current, _) {
        return MacosSegmentedControl<AvesThemeBrightness>(
          segments: const [
            MacosSegment(value: AvesThemeBrightness.light, label: '浅色', icon: Icons.light_mode_outlined),
            MacosSegment(value: AvesThemeBrightness.dark, label: '深色', icon: Icons.dark_mode_outlined),
          ],
          selected: current == AvesThemeBrightness.dark ? AvesThemeBrightness.dark : AvesThemeBrightness.light,
          onChanged: (b) => settings.themeBrightness = b,
        );
      },
    );
  }

  Widget _buildInlineSubPage(BuildContext context, _SubPageEntry entry) {
    final palette = MacosPalette.of(context);
    final isDark = palette.isDark;
    return KeyedSubtree(
      key: ValueKey('sub:${entry.routeName}:${_subPageStack.length}'),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(28, 8, 28, 32),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 660),
              child: Theme(
                data: _macosSettingsTheme(context),
                child: DesktopSettingsNavScope(
                  openSubPage: _openInlineSubPage,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(entry.title, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: palette.primaryText)),
                      const SizedBox(height: 16),
                      _GroupedCard(
                        isDark: isDark,
                        child: Builder(builder: entry.builder),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGlobalSearchResults(BuildContext context, List<_SettingsCategoryMeta> categories, MacosPalette palette) {
    final isDark = palette.isDark;
    return FutureBuilder<List<(String, SettingsTile)>>(
      key: ValueKey('search:$_searchQuery'),
      future: () async {
        final out = <(String, SettingsTile)>[];
        for (final c in categories) {
          final sec = c.section;
          if (sec == null) continue;
          final tiles = await sec.tiles(context);
          for (final t in tiles) {
            if (t.title(context).toLowerCase().contains(_searchQuery)) {
              out.add((c.title, t));
            }
          }
        }
        return out;
      }(),
      builder: (context, snap) {
        final items = snap.data ?? const [];
        return ListView(
          key: ValueKey('search-list:$_searchQuery'),
          padding: const EdgeInsets.fromLTRB(28, 8, 28, 32),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 660),
                child: Theme(
                  data: _macosSettingsTheme(context),
                  child: DesktopSettingsNavScope(
                    openSubPage: _openInlineSubPage,
                    child: items.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.only(top: 48),
                            child: Center(child: Text('没有找到与「$_searchQuery」相关的设置', style: TextStyle(fontSize: 13, color: palette.secondaryText))),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final groupKey in items.map((e) => e.$1).toSet()) ...[
                                Padding(
                                  padding: const EdgeInsets.only(left: 4, top: 10, bottom: 8),
                                  child: Text(groupKey, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: palette.secondaryText)),
                                ),
                                _GroupedCard(
                                  isDark: isDark,
                                  child: Column(
                                    children: _joinDividers(
                                      items.where((e) => e.$1 == groupKey).map((e) => Padding(
                                            padding: const EdgeInsets.symmetric(horizontal: 4),
                                            child: e.$2.build(context),
                                          )),
                                      palette.divider,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                              ],
                            ],
                          ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildFoldersPanel(BuildContext context, MacosPalette palette) {
    final isDark = palette.isDark;
    final folders = _folderManager.folders;

    return ListView(
      key: const ValueKey('panel:folders'),
      padding: const EdgeInsets.fromLTRB(28, 8, 28, 32),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 660),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('文件夹与相簿', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: palette.primaryText)),
                const SizedBox(height: 6),
                Text(
                  'Aves 只会扫描下方指定的文件夹，不会访问桌面或下载目录里的无关图片。',
                  style: TextStyle(fontSize: 12.5, color: palette.secondaryText),
                ),
                const SizedBox(height: 18),

                Text('已授权的访问目录', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: palette.secondaryText)),
                const SizedBox(height: 8),
                _GroupedCard(
                  isDark: isDark,
                  child: Column(
                    children: [
                      if (folders.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(20),
                          child: Text('尚未选择文件夹', style: TextStyle(fontSize: 13, color: palette.secondaryText)),
                        )
                      else
                        ..._joinDividers(
                          folders.map((path) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                              child: Row(
                                children: [
                                  Container(
                                    width: 32,
                                    height: 32,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF007AFF).withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: const Icon(Icons.folder_rounded, size: 18, color: Color(0xFF007AFF)),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(p.basename(path), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: palette.primaryText)),
                                        const SizedBox(height: 2),
                                        Text(path, style: TextStyle(fontSize: 11.5, color: palette.secondaryText)),
                                      ],
                                    ),
                                  ),
                                  MacosToolbarButton(
                                    icon: Icons.launch_rounded,
                                    tooltip: '在访达中打开',
                                    onPressed: () => appService.open(path, 'inode/directory', forceChooser: false),
                                  ),
                                  MacosToolbarButton(
                                    icon: Icons.remove_circle_outline_rounded,
                                    tooltip: '移除此文件夹',
                                    destructive: true,
                                    onPressed: () async {
                                      await _folderManager.removeFolder(path);
                                      await _reloadLibrary();
                                    },
                                  ),
                                ],
                              ),
                            );
                          }),
                          palette.divider,
                        ),
                      // Action row inside group card (System Settings style)
                      InkWell(
                        onTap: () async {
                          if (await _folderManager.chooseSingleFolder()) {
                            await _reloadLibrary();
                          }
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          child: Row(
                            children: [
                              Icon(Icons.folder_open_rounded, size: 16, color: palette.accent),
                              const SizedBox(width: 10),
                              Text('更换主文件夹…', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: palette.accent)),
                            ],
                          ),
                        ),
                      ),
                      Container(height: 0.5, margin: const EdgeInsets.only(left: 16), color: palette.divider),
                      InkWell(
                        onTap: () async {
                          if (await _folderManager.addFolder()) {
                            await _reloadLibrary();
                          }
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          child: Row(
                            children: [
                              Icon(Icons.add_rounded, size: 16, color: palette.accent),
                              const SizedBox(width: 10),
                              Text('添加额外文件夹…', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: palette.accent)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 20),
                Row(
                  children: [
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: palette.primaryText,
                        backgroundColor: isDark ? const Color(0xFF2C2C30) : Colors.white,
                        side: BorderSide(color: palette.divider),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      onPressed: _reloadLibrary,
                      icon: const Icon(Icons.refresh_rounded, size: 15),
                      label: const Text('立即重新扫描图库', style: TextStyle(fontSize: 12.5)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSectionPanel(BuildContext context, SettingsSection section, MacosPalette palette) {
    final isDark = palette.isDark;
    return FutureBuilder<List<SettingsTile>>(
      key: ValueKey('sec:${section.key}'),
      future: section.tiles(context),
      builder: (context, snapshot) {
        final tiles = snapshot.data ?? const <SettingsTile>[];
        return ListView(
          key: ValueKey('panel:${section.key}'),
          padding: const EdgeInsets.fromLTRB(28, 8, 28, 32),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 660),
                child: Theme(
                  data: _macosSettingsTheme(context),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(section.title(context), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: palette.primaryText)),
                      const SizedBox(height: 18),
                      _GroupedCard(
                        isDark: isDark,
                        child: tiles.isEmpty
                            ? Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text('加载中…', style: TextStyle(fontSize: 12.5, color: palette.secondaryText)),
                              )
                            : Column(
                                children: _joinDividers(
                                  tiles.map((t) => Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        child: t.build(context),
                                      )),
                                  palette.divider,
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  ThemeData _macosSettingsTheme(BuildContext context) {
    final base = Theme.of(context);
    final palette = MacosPalette.of(context);
    return base.copyWith(
      splashFactory: NoSplash.splashFactory,
      dividerColor: palette.divider,
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        dense: true,
        minVerticalPadding: 6,
        iconColor: palette.accent,
        textColor: palette.primaryText,
        titleTextStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.w400, color: palette.primaryText),
        subtitleTextStyle: TextStyle(fontSize: 11.5, color: palette.secondaryText),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.all(Colors.white),
        trackColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? const Color(0xFF34C759) : (palette.isDark ? const Color(0xFF4A4A4E) : const Color(0xFFD1D1D6))),
        trackOutlineWidth: WidgetStateProperty.all(0),
      ),
      radioTheme: RadioThemeData(fillColor: WidgetStateProperty.all(palette.accent)),
      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: palette.accent)),
    );
  }

  List<Widget> _joinDividers(Iterable<Widget> items, Color color) {
    final list = items.toList();
    final out = <Widget>[];
    for (var i = 0; i < list.length; i++) {
      if (i > 0) {
        out.add(Container(height: 0.5, margin: const EdgeInsets.only(left: 20), color: color));
      }
      out.add(list[i]);
    }
    return out;
  }
}

class _GroupedCard extends StatelessWidget {
  final bool isDark;
  final Widget child;

  const _GroupedCard({required this.isDark, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF2A2A2E) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: isDark ? const Color(0x1FFFFFFF) : const Color(0x14000000), width: 0.8),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: child,
      ),
    );
  }
}

class _CircleBackButton extends StatelessWidget {
  final MacosPalette palette;
  final VoidCallback onTap;
  final String tooltip;

  const _CircleBackButton({required this.palette, required this.onTap, required this.tooltip});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: palette.canvasBg,
              border: Border.all(color: palette.divider, width: 0.8),
            ),
            child: Icon(Icons.chevron_left_rounded, size: 20, color: palette.primaryText),
          ),
        ),
      ),
    );
  }
}

class _SystemSettingsSidebarRow extends StatefulWidget {
  final _SettingsCategoryMeta meta;
  final bool selected;
  final VoidCallback onTap;

  const _SystemSettingsSidebarRow({required this.meta, required this.selected, required this.onTap});

  @override
  State<_SystemSettingsSidebarRow> createState() => _SystemSettingsSidebarRowState();
}

class _SystemSettingsSidebarRowState extends State<_SystemSettingsSidebarRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    final bgColor = widget.selected
        ? (palette.isDark ? const Color(0xFF454549) : const Color(0xFFD8D8DC))
        : _hovered
            ? (palette.isDark ? const Color(0x10FFFFFF) : const Color(0x0A000000))
            : Colors.transparent;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(color: bgColor, borderRadius: BorderRadius.circular(7)),
            child: Row(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: widget.meta.badgeColor,
                    borderRadius: BorderRadius.circular(5.5),
                  ),
                  child: Icon(widget.meta.icon, size: 13, color: Colors.white),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.meta.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w400,
                      color: palette.primaryText,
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
