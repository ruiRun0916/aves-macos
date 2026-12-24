import 'package:aves/model/settings/settings.dart';
import 'package:aves/model/source/collection_source.dart';
import 'package:aves/services/common/services.dart';
import 'package:aves/services/macos/macos_folder_manager.dart';
import 'package:aves/services/macos/macos_media_fetch_service.dart';
import 'package:aves/widgets/collection/collection_page.dart';
import 'package:aves/widgets/desktop/macos_ui.dart';
import 'package:aves/widgets/settings/common/macos_settings_widgets.dart';
import 'package:aves_model/aves_model.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

enum _SettingsPane {
  folders,
  appearance,
  grid,
  viewer,
  privacy,
  shortcuts,
}

class _PaneMeta {
  final _SettingsPane pane;
  final String title;
  final String subtitle;
  final List<String> keywords;

  const _PaneMeta({
    required this.pane,
    required this.title,
    required this.subtitle,
    required this.keywords,
  });
}

/// Clean, typography-first native macOS Settings for Aves:
/// - ZERO cheap colorful Material icon boxes in the sidebar or cards
/// - Comfortable macOS 26 proportions: 58pt header, 36pt back circle, 236pt sidebar, 38pt rows, 14.5pt typography
/// - All controls editable inline (zero nested 2nd/3rd-level mobile page jumps)
/// - Esc returns cleanly to the gallery
class SettingsDesktopPage extends StatefulWidget {
  const SettingsDesktopPage({super.key});

  @override
  State<SettingsDesktopPage> createState() => _SettingsDesktopPageState();
}

class _SettingsDesktopPageState extends State<SettingsDesktopPage> {
  static const List<_PaneMeta> _panes = [
    _PaneMeta(
      pane: _SettingsPane.folders,
      title: '文件夹与图库',
      subtitle: '管理访问目录、排序方式与分组',
      keywords: ['文件夹', '目录', '扫描', '相簿', '排序', '分组', 'folder', 'sort'],
    ),
    _PaneMeta(
      pane: _SettingsPane.appearance,
      title: '外观与显示',
      subtitle: '主题模式、默认布局与毛玻璃效果',
      keywords: ['外观', '深色', '浅色', '纯黑', '主题', '毛玻璃', '布局', '瀑布流', 'theme', 'dark', 'light'],
    ),
    _PaneMeta(
      pane: _SettingsPane.grid,
      title: '网格与缩略图',
      subtitle: '缩略图大小与角标显示开关',
      keywords: ['缩略图', '网格', '大小', '收藏', '评分', '动图', '视频', 'thumbnail', 'grid'],
    ),
    _PaneMeta(
      pane: _SettingsPane.viewer,
      title: '大图查看器',
      subtitle: '顶部栏、底部胶片条、背景与幻灯片',
      keywords: ['大图', '查看器', '胶片', '背景', '幻灯片', 'viewer', 'filmstrip'],
    ),
    _PaneMeta(
      pane: _SettingsPane.privacy,
      title: '隐私与回收站',
      subtitle: '最近删除保护、确认弹窗与缓存清理',
      keywords: ['回收站', '废纸篓', '删除', '确认', '缓存', '隐私', 'trash', 'cache'],
    ),
    _PaneMeta(
      pane: _SettingsPane.shortcuts,
      title: '快捷键一览',
      subtitle: 'Mac 桌面键盘与鼠标拖拽操作指南',
      keywords: ['快捷键', '键盘', '拖拽', '方向键', 'shortcut', 'key'],
    ),
  ];

  final MacosFolderManager _folderManager = MacosFolderManager.instance;
  final TextEditingController _searchController = TextEditingController();
  _SettingsPane _selectedPane = _SettingsPane.folders;
  String _searchQuery = '';
  ({int bytes, int count})? _diskCacheStats;

  @override
  void initState() {
    super.initState();
    _folderManager.addListener(_onFoldersChanged);
    _folderManager.init();
    HardwareKeyboard.instance.addHandler(_onKeyEvent);
    _refreshDiskCacheStats();
  }

  Future<void> _refreshDiskCacheStats() async {
    final stats = await MacosMediaFetchService.getDiskCacheStats();
    if (mounted) {
      setState(() => _diskCacheStats = stats);
    }
  }

  String _formatCacheBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKeyEvent);
    _folderManager.removeListener(_onFoldersChanged);
    _searchController.dispose();
    super.dispose();
  }

  bool _onKeyEvent(KeyEvent event) {
    if (!mounted || event is! KeyDownEvent) return false;
    if (ModalRoute.of(context)?.isCurrent != true) return false;
    final focusContext = FocusManager.instance.primaryFocus?.context;
    final typing = focusContext != null &&
        (focusContext.widget is EditableText || focusContext.findAncestorWidgetOfExactType<EditableText>() != null);
    if (event.logicalKey == LogicalKeyboardKey.escape && !typing) {
      Navigator.maybeOf(context)?.pop();
      return true;
    }
    return false;
  }

  void _onFoldersChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _reloadLibrary() async {
    final source = context.read<CollectionSource>();
    await localMediaDb.clearEntries();
    source.clearEntries();
    await source.init(scope: CollectionSource.fullScope);
    if (mounted) {
      showMacosToast(context, '已重新扫描图库', icon: Icons.check_circle_outline_rounded);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    final isDark = palette.isDark;
    final canvasBg = isDark ? const Color(0xFF1A1A1D) : const Color(0xFFF3F3F7);
    final sidebarBg = palette.sidebarBg;

    final filteredPanes = _searchQuery.isEmpty
        ? _panes
        : _panes.where((m) {
            final q = _searchQuery.toLowerCase();
            return m.title.toLowerCase().contains(q) ||
                m.subtitle.toLowerCase().contains(q) ||
                m.keywords.any((k) => k.toLowerCase().contains(q));
          }).toList();

    final currentMeta = _panes.firstWhere((m) => m.pane == _selectedPane);

    return Scaffold(
      backgroundColor: canvasBg,
      body: Row(
        children: [
          // ---- Clean Typography-Only Left Sidebar (236pt, zero cheap icon boxes) ----
          Container(
            width: 236,
            color: sidebarBg,
            child: Column(
              children: [
                // 58pt titlebar clearing native macOS traffic lights completely
                const MacosWindowDragArea(
                  child: SizedBox(height: 58, width: double.infinity),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: SizedBox(
                    height: 34,
                    child: TextField(
                      controller: _searchController,
                      onChanged: (v) {
                        setState(() {
                          _searchQuery = v.trim();
                          if (_searchQuery.isNotEmpty) {
                            final match = _panes.where((m) {
                              final q = _searchQuery.toLowerCase();
                              return m.title.toLowerCase().contains(q) ||
                                  m.subtitle.toLowerCase().contains(q) ||
                                  m.keywords.any((k) => k.toLowerCase().contains(q));
                            });
                            if (match.isNotEmpty && !match.any((m) => m.pane == _selectedPane)) {
                              _selectedPane = match.first.pane;
                            }
                          }
                        });
                      },
                      style: TextStyle(fontSize: 14, color: palette.primaryText),
                      decoration: InputDecoration(
                        hintText: '搜索设置',
                        hintStyle: TextStyle(fontSize: 14, color: palette.secondaryText),
                        prefixIcon: Icon(Icons.search_rounded, size: 17, color: palette.secondaryText),
                        prefixIconConstraints: const BoxConstraints(minWidth: 34, maxWidth: 34),
                        suffixIcon: _searchQuery.isNotEmpty
                            ? GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => setState(() {
                                  _searchController.clear();
                                  _searchQuery = '';
                                }),
                                child: Icon(Icons.cancel_rounded, size: 16, color: palette.secondaryText),
                              )
                            : null,
                        suffixIconConstraints: const BoxConstraints(minWidth: 28, maxWidth: 28),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(vertical: 7),
                        filled: true,
                        fillColor: isDark ? const Color(0xFF2E2E33) : Colors.white,
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(17),
                          borderSide: BorderSide(color: palette.divider, width: 0.8),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(17),
                          borderSide: BorderSide(color: palette.accent, width: 1.4),
                        ),
                      ),
                    ),
                  ),
                ),

                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    children: filteredPanes.map((meta) {
                      return _SidebarCategoryItem(
                        meta: meta,
                        selected: meta.pane == _selectedPane,
                        onTap: () => setState(() => _selectedPane = meta.pane),
                      );
                    }).toList(),
                  ),
                ),

                Container(height: 0.75, color: palette.divider),
                Container(
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Aves for macOS',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: palette.secondaryText),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Esc 返回',
                        style: TextStyle(fontSize: 11.5, color: palette.secondaryText.withValues(alpha: 0.78)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          Container(width: 0.75, color: palette.divider),

          // ---- Right Settings Detail Pane ----
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Unified 58pt header matching gallery toolbar
                Container(
                  height: 58,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  decoration: BoxDecoration(
                    color: canvasBg,
                    border: Border(bottom: BorderSide(color: palette.divider, width: 0.6)),
                  ),
                  child: Row(
                    children: [
                      MacosGlassCircleButton(
                        icon: Icons.chevron_left_rounded,
                        tooltip: '返回图库 (Esc)',
                        size: 36,
                        iconSize: 23,
                        onPressed: () => Navigator.maybeOf(context)?.pop(),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: MacosWindowDragArea(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              currentMeta.title,
                              style: TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w600,
                                color: palette.primaryText,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    child: ListView(
                      key: ValueKey(_selectedPane),
                      padding: const EdgeInsets.fromLTRB(30, 24, 30, 40),
                      children: [
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 680),
                            child: switch (_selectedPane) {
                              _SettingsPane.folders => _buildFoldersPane(context, palette),
                              _SettingsPane.appearance => _buildAppearancePane(context, palette),
                              _SettingsPane.grid => _buildGridPane(context, palette),
                              _SettingsPane.viewer => _buildViewerPane(context, palette),
                              _SettingsPane.privacy => _buildPrivacyPane(context, palette),
                              _SettingsPane.shortcuts => _buildShortcutsPane(context, palette),
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==================== 1. 文件夹与图库 ====================
  Widget _buildFoldersPane(BuildContext context, MacosPalette palette) {
    final source = context.watch<CollectionSource>();
    final folders = _folderManager.folders;
    final currentSort = context.select<Settings, SortFactor>((s) => s.getStoredCollectionSortFactor(const {}));
    final currentReverse = context.select<Settings, bool>((s) => s.getStoredCollectionSortReverse(const {}));
    final currentSection = context.select<Settings, EntrySectionFactor>((s) => s.getStoredCollectionSectionFactor(const {}));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _GroupLabel('已授权的访问目录', subtitle: 'Aves 只扫描下方文件夹，绝不读取桌面或下载目录的无关文件。'),
        _GroupedCard(
          palette: palette,
          children: [
            if (folders.isEmpty)
              Padding(
                padding: const EdgeInsets.all(18),
                child: Text('尚未选择任何图片文件夹', style: TextStyle(fontSize: 14, color: palette.secondaryText)),
              )
            else
              ...folders.map((path) {
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.basename(path),
                              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: palette.primaryText),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              path,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12.5, color: palette.secondaryText),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      _SubtleTextBtn(
                        label: '在访达中打开',
                        color: palette.primaryText,
                        onTap: () => appService.open(path, 'inode/directory', forceChooser: false),
                      ),
                      const SizedBox(width: 8),
                      _SubtleTextBtn(
                        label: '移除',
                        color: palette.destructive,
                        onTap: () async {
                          await _folderManager.removeFolder(path);
                          await _reloadLibrary();
                        },
                      ),
                    ],
                  ),
                );
              }),
            _InlineActionRow(
              label: '更换主图片文件夹…',
              accent: palette.accent,
              onTap: () async {
                if (await _folderManager.chooseSingleFolder()) {
                  await _reloadLibrary();
                }
              },
            ),
            _InlineActionRow(
              label: '追加其他图片文件夹…',
              accent: palette.accent,
              onTap: () async {
                if (await _folderManager.addFolder()) {
                  await _reloadLibrary();
                }
              },
            ),
          ],
        ),

        const SizedBox(height: 16),

        _GroupedCard(
          palette: palette,
          children: [
            _SettingLine(
              title: '图库统计',
              subtitle: '共 ${source.visibleEntries.length} 张媒体 · ${source.rawAlbums.length} 个相簿',
              trailing: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: palette.primaryText,
                  side: BorderSide(color: palette.divider),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  minimumSize: const Size(0, 32),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: _reloadLibrary,
                child: const Text('重新扫描', style: TextStyle(fontSize: 13)),
              ),
            ),
          ],
        ),

        const SizedBox(height: 24),
        const _GroupLabel('排序与分组'),
        _GroupedCard(
          palette: palette,
          children: [
            _SettingLine(
              title: '排序依据',
              trailing: MacosSegmentedControl<SortFactor>(
                selected: const [SortFactor.date, SortFactor.albumItemName, SortFactor.size, SortFactor.rating].contains(currentSort)
                    ? currentSort
                    : SortFactor.date,
                segments: const [
                  MacosSegment(value: SortFactor.date, label: '日期'),
                  MacosSegment(value: SortFactor.albumItemName, label: '名称'),
                  MacosSegment(value: SortFactor.size, label: '大小'),
                  MacosSegment(value: SortFactor.rating, label: '评分'),
                ],
                onChanged: (f) => settings.setStoredCollectionSortFactor(const {}, f),
              ),
            ),
            _SettingLine(
              title: '倒序排列',
              subtitle: '开启后最新照片排在最前（或 Z→A）',
              trailing: MacosToggle(
                value: !currentReverse,
                onChanged: (v) => settings.setStoredCollectionSortReverse(const {}, !v),
              ),
            ),
            _SettingLine(
              title: '日期分组方式',
              trailing: MacosSegmentedControl<EntrySectionFactor>(
                selected: const [
                  EntrySectionFactor.month,
                  EntrySectionFactor.day,
                  EntrySectionFactor.album,
                  EntrySectionFactor.none,
                ].contains(currentSection)
                    ? currentSection
                    : EntrySectionFactor.month,
                segments: const [
                  MacosSegment(value: EntrySectionFactor.month, label: '按月'),
                  MacosSegment(value: EntrySectionFactor.day, label: '按日'),
                  MacosSegment(value: EntrySectionFactor.album, label: '按相簿'),
                  MacosSegment(value: EntrySectionFactor.none, label: '不分组'),
                ],
                onChanged: (sec) => settings.setStoredCollectionSectionFactor(const {}, sec),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ==================== 2. 外观与显示 ====================
  Widget _buildAppearancePane(BuildContext context, MacosPalette palette) {
    final brightness = context.select<Settings, AvesThemeBrightness>((s) => s.themeBrightness);
    final layout = context.select<Settings, TileLayout>((s) => s.getTileLayout(CollectionPage.routeName));
    final blurEnabled = context.select<Settings, bool>((s) => s.enableBlurEffect);
    final activeLayout = (layout == TileLayout.mosaic || layout == TileLayout.grid || layout == TileLayout.list)
        ? layout
        : TileLayout.mosaic;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _GroupLabel('外观模式'),
        _GroupedCard(
          palette: palette,
          children: [
            Padding(
              padding: const EdgeInsets.all(18),
              child: Row(
                children: [
                  Expanded(
                    child: _ThemePreviewCard(
                      label: '浅色',
                      selected: brightness == AvesThemeBrightness.light,
                      windowBg: const Color(0xFFFFFFFF),
                      sidebarBg: const Color(0xFFF2F2F5),
                      accent: const Color(0xFF007AFF),
                      onTap: () => settings.themeBrightness = AvesThemeBrightness.light,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _ThemePreviewCard(
                      label: '深色',
                      selected: brightness == AvesThemeBrightness.dark,
                      windowBg: const Color(0xFF1C1C1F),
                      sidebarBg: const Color(0xFF28282D),
                      accent: const Color(0xFF0A84FF),
                      onTap: () => settings.themeBrightness = AvesThemeBrightness.dark,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _ThemePreviewCard(
                      label: '纯黑',
                      selected: brightness == AvesThemeBrightness.black,
                      windowBg: const Color(0xFF000000),
                      sidebarBg: const Color(0xFF141416),
                      accent: const Color(0xFF0A84FF),
                      onTap: () => settings.themeBrightness = AvesThemeBrightness.black,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _ThemePreviewCard(
                      label: '跟随系统',
                      selected: brightness == AvesThemeBrightness.system,
                      windowBg: const Color(0xFFFFFFFF),
                      sidebarBg: const Color(0xFF222226),
                      accent: const Color(0xFF007AFF),
                      splitHalf: true,
                      onTap: () => settings.themeBrightness = AvesThemeBrightness.system,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),

        const SizedBox(height: 24),
        const _GroupLabel('布局与视觉质感'),
        _GroupedCard(
          palette: palette,
          children: [
            _SettingLine(
              title: '默认照片墙布局',
              subtitle: '瀑布流保持每张插画完整宽高比，方格更整齐紧凑',
              trailing: MacosSegmentedControl<TileLayout>(
                selected: activeLayout,
                segments: const [
                  MacosSegment(value: TileLayout.mosaic, label: '瀑布流'),
                  MacosSegment(value: TileLayout.grid, label: '方格'),
                  MacosSegment(value: TileLayout.list, label: '列表'),
                ],
                onChanged: (l) => settings.setTileLayout(CollectionPage.routeName, l),
              ),
            ),
            _SettingLine(
              title: '半透明毛玻璃效果',
              subtitle: '用于顶部浮层、右键菜单和大图预览栏',
              trailing: MacosToggle(
                value: blurEnabled,
                onChanged: (v) => settings.enableBlurEffect = v,
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ==================== 3. 网格与缩略图 ====================
  Widget _buildGridPane(BuildContext context, MacosPalette palette) {
    final extent = context.select<Settings, double>((s) => s.getTileExtent(CollectionPage.routeName));
    final effectiveExtent = (extent <= 0 ? 150.0 : extent).clamp(64.0, 300.0);
    final showFav = context.select<Settings, bool>((s) => s.showThumbnailFavourite);
    final showFormat = context.select<Settings, bool>((s) => s.showThumbnailFormat);
    final showRating = context.select<Settings, bool>((s) => s.showThumbnailRating);
    final showVideoDuration = context.select<Settings, bool>((s) => s.showThumbnailVideoDuration);
    final showRaw = context.select<Settings, bool>((s) => s.showThumbnailRaw);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _GroupLabel('缩略图尺寸'),
        _GroupedCard(
          palette: palette,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('默认缩略图边长', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: palette.primaryText)),
                        const SizedBox(height: 2),
                        Text('也可以直接在图库顶部滑块或按 ⌘+ / ⌘- 缩放', style: TextStyle(fontSize: 12.5, color: palette.secondaryText)),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 180,
                    child: Slider(
                      min: 64,
                      max: 300,
                      value: effectiveExtent,
                      onChanged: (v) => settings.setTileExtent(CollectionPage.routeName, v),
                    ),
                  ),
                  SizedBox(
                    width: 52,
                    child: Text(
                      '${effectiveExtent.round()}px',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 13,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: palette.secondaryText,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),

        const SizedBox(height: 24),
        const _GroupLabel('缩略图角标'),
        _GroupedCard(
          palette: palette,
          children: [
            _SettingLine(
              title: '显示收藏心形角标',
              trailing: MacosToggle(value: showFav, onChanged: (v) => settings.showThumbnailFavourite = v),
            ),
            _SettingLine(
              title: '显示动图 / 特殊格式角标',
              subtitle: '在 GIF / WebP 动图等特殊格式上显示标记',
              trailing: MacosToggle(value: showFormat, onChanged: (v) => settings.showThumbnailFormat = v),
            ),
            _SettingLine(
              title: '显示视频时长',
              trailing: MacosToggle(value: showVideoDuration, onChanged: (v) => settings.showThumbnailVideoDuration = v),
            ),
            _SettingLine(
              title: '显示星级评分',
              trailing: MacosToggle(value: showRating, onChanged: (v) => settings.showThumbnailRating = v),
            ),
            _SettingLine(
              title: '显示 RAW 格式角标',
              trailing: MacosToggle(value: showRaw, onChanged: (v) => settings.showThumbnailRaw = v),
            ),
          ],
        ),
      ],
    );
  }

  // ==================== 4. 大图查看器 ====================
  Widget _buildViewerPane(BuildContext context, MacosPalette palette) {
    final showOnOpen = context.select<Settings, bool>((s) => s.showOverlayOnOpening);
    final showFilmstrip = context.select<Settings, bool>((s) => s.showOverlayThumbnailPreview);
    final showZoom = context.select<Settings, bool>((s) => s.showOverlayZoomLevel);
    final imageBg = context.select<Settings, EntryBackground>((s) => s.imageBackground);
    final slideshowInterval = context.select<Settings, int>((s) => s.slideshowInterval);
    final slideshowRepeat = context.select<Settings, bool>((s) => s.slideshowRepeat);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _GroupLabel('查看器界面'),
        _GroupedCard(
          palette: palette,
          children: [
            _SettingLine(
              title: '打开大图时显示顶部工具栏',
              subtitle: '单击图片任意空白处可随时隐藏或唤出控制栏',
              trailing: MacosToggle(value: showOnOpen, onChanged: (v) => settings.showOverlayOnOpening = v),
            ),
            _SettingLine(
              title: '显示底部缩略图胶片条',
              subtitle: '仿 macOS 原生相册底部快速预览条，支持点击跳转',
              trailing: MacosToggle(value: showFilmstrip, onChanged: (v) => settings.showOverlayThumbnailPreview = v),
            ),
            _SettingLine(
              title: '缩放时显示比例百分比',
              trailing: MacosToggle(value: showZoom, onChanged: (v) => settings.showOverlayZoomLevel = v),
            ),
            _SettingLine(
              title: '透明 PNG 图片背景',
              subtitle: '用于查看带透明通道的二次元立绘或贴纸',
              trailing: MacosSegmentedControl<EntryBackground>(
                selected: imageBg,
                segments: const [
                  MacosSegment(value: EntryBackground.black, label: '纯黑'),
                  MacosSegment(value: EntryBackground.white, label: '纯白'),
                  MacosSegment(value: EntryBackground.checkered, label: '棋盘格'),
                ],
                onChanged: (v) => settings.imageBackground = v,
              ),
            ),
          ],
        ),

        const SizedBox(height: 24),
        const _GroupLabel('幻灯片放映'),
        _GroupedCard(
          palette: palette,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              child: Row(
                children: [
                  Expanded(
                    child: Text('切换间隔', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: palette.primaryText)),
                  ),
                  SizedBox(
                    width: 176,
                    child: Slider(
                      min: 1,
                      max: 30,
                      divisions: 29,
                      value: slideshowInterval.clamp(1, 30).toDouble(),
                      onChanged: (v) => settings.slideshowInterval = v.round(),
                    ),
                  ),
                  SizedBox(
                    width: 48,
                    child: Text(
                      '$slideshowInterval 秒',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 13,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: palette.secondaryText,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            _SettingLine(
              title: '循环播放',
              trailing: MacosToggle(value: slideshowRepeat, onChanged: (v) => settings.slideshowRepeat = v),
            ),
          ],
        ),
      ],
    );
  }

  // ==================== 5. 隐私与回收站 ====================
  Widget _buildPrivacyPane(BuildContext context, MacosPalette palette) {
    final enableBin = context.select<Settings, bool>((s) => s.enableBin);
    final confirmBin = context.select<Settings, bool>((s) => s.confirmMoveToBin);
    final confirmForever = context.select<Settings, bool>((s) => s.confirmDeleteForever);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _GroupLabel('删除保护'),
        _GroupedCard(
          palette: palette,
          children: [
            _SettingLine(
              title: '启用「最近删除」回收站',
              subtitle: '删除的照片会先移入系统废纸篓，防止误删',
              trailing: MacosToggle(value: enableBin, onChanged: (v) => settings.enableBin = v),
            ),
            _SettingLine(
              title: '移到废纸篓前弹窗确认',
              trailing: MacosToggle(value: confirmBin, onChanged: (v) => settings.confirmMoveToBin = v),
            ),
            _SettingLine(
              title: '永久删除前弹窗确认',
              trailing: MacosToggle(value: confirmForever, onChanged: (v) => settings.confirmDeleteForever = v),
            ),
          ],
        ),

        const SizedBox(height: 24),
        const _GroupLabel('缓存维护'),
        _GroupedCard(
          palette: palette,
          children: [
            _SettingLine(
              title: '清理缩略图与内存缓存',
              subtitle: _diskCacheStats != null
                  ? 'SSD 硬件加速缓存：${_formatCacheBytes(_diskCacheStats!.bytes)}（${_diskCacheStats!.count} 张，上限 512 MB 自动清理）'
                  : '如外部修改了图片后缩略图未刷新，可点此立即重建缓存',
              trailing: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: palette.primaryText,
                  side: BorderSide(color: palette.divider),
                  padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 7),
                  minimumSize: const Size(0, 32),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: () async {
                  PaintingBinding.instance.imageCache.clear();
                  PaintingBinding.instance.imageCache.clearLiveImages();
                  await mediaFetchService.clearImageDiskCache();
                  await _refreshDiskCacheStats();
                  if (context.mounted) {
                    showMacosToast(context, '已清理内存与磁盘缩略图缓存', icon: Icons.check_rounded);
                  }
                },
                child: const Text('立即清理', style: TextStyle(fontSize: 13)),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ==================== 6. 快捷键一览 ====================
  Widget _buildShortcutsPane(BuildContext context, MacosPalette palette) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _GroupLabel('图库选择与拖拽'),
        _GroupedCard(
          palette: palette,
          children: const [
            _ShortcutLine(label: '选中单张照片（联动信息栏）', keys: ['单击']),
            _ShortcutLine(label: '打开大图查看器', keys: ['双击', 'Space', 'Enter']),
            _ShortcutLine(label: '多选 / 取消选中', keys: ['⌘', '单击']),
            _ShortcutLine(label: '连续范围多选', keys: ['⇧', '单击']),
            _ShortcutLine(label: '移动到侧边栏相簿', keys: ['左键拖拽']),
            _ShortcutLine(label: '复制到侧边栏相簿', keys: ['⌥', '左键拖拽']),
            _ShortcutLine(label: '全选 / 取消选择', keys: ['⌘A', 'Esc']),
          ],
        ),
        const SizedBox(height: 20),
        const _GroupLabel('方向键与大图查看器'),
        _GroupedCard(
          palette: palette,
          children: const [
            _ShortcutLine(label: '上下左右移动选中 / 切换大图', keys: ['←', '↑', '↓', '→']),
            _ShortcutLine(label: '按住方向键高速连续翻图', keys: ['长按 ← / →']),
            _ShortcutLine(label: '跳至第一张 / 最后一张', keys: ['Home', 'End']),
            _ShortcutLine(label: '大图放大 / 缩小 / 适应窗口 / 100%', keys: ['⌘+', '⌘-', '⌘0', '⌘1']),
            _ShortcutLine(label: '按住 Command 滚轮缩放', keys: ['⌘', '滚轮']),
            _ShortcutLine(label: '收藏 / 取消收藏', keys: ['F']),
            _ShortcutLine(label: '顺时针 / 逆时针旋转 90°', keys: ['R', '⇧R']),
            _ShortcutLine(label: '移到废纸篓', keys: ['⌘⌫', 'Delete']),
          ],
        ),
        const SizedBox(height: 20),
        const _GroupLabel('窗口与视图'),
        _GroupedCard(
          palette: palette,
          children: const [
            _ShortcutLine(label: '放大 / 缩小缩略图网格', keys: ['⌘+', '⌘-', '双指捏合']),
            _ShortcutLine(label: '显示 / 隐藏照片信息栏', keys: ['⌘I', 'I']),
            _ShortcutLine(label: '显示 / 隐藏左侧边栏', keys: ['⌘\\', '⌥⌘S']),
            _ShortcutLine(label: '返回 / 前进上一相簿', keys: ['⌘[', '⌘]']),
            _ShortcutLine(label: '聚焦搜索框', keys: ['⌘F']),
            _ShortcutLine(label: '选择图片文件夹 / 重新扫描', keys: ['⌘O', '⌘R']),
            _ShortcutLine(label: '打开偏好设置', keys: ['⌘,']),
          ],
        ),
      ],
    );
  }
}

/// Pure, clean typography-only sidebar item (ZERO low-quality colored icon squares).
class _SidebarCategoryItem extends StatefulWidget {
  final _PaneMeta meta;
  final bool selected;
  final VoidCallback onTap;

  const _SidebarCategoryItem({required this.meta, required this.selected, required this.onTap});

  @override
  State<_SidebarCategoryItem> createState() => _SidebarCategoryItemState();
}

class _SidebarCategoryItemState extends State<_SidebarCategoryItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    final bg = widget.selected
        ? palette.sidebarSelectedBg
        : _hovered
            ? palette.controlHover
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
            duration: const Duration(milliseconds: 110),
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                widget.meta.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w400,
                  color: widget.selected ? palette.primaryText : palette.primaryText.withValues(alpha: 0.88),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SubtleTextBtn extends StatefulWidget {
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _SubtleTextBtn({required this.label, required this.color, required this.onTap});

  @override
  State<_SubtleTextBtn> createState() => _SubtleTextBtnState();
}

class _SubtleTextBtnState extends State<_SubtleTextBtn> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: _hovered ? palette.controlHover : palette.controlFill.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Text(
            widget.label,
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: widget.color),
          ),
        ),
      ),
    );
  }
}

class _GroupLabel extends StatelessWidget {
  final String title;
  final String? subtitle;

  const _GroupLabel(this.title, {this.subtitle});

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: palette.secondaryText),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 2.5),
            Text(subtitle!, style: TextStyle(fontSize: 12.5, color: palette.secondaryText.withValues(alpha: 0.85))),
          ],
        ],
      ),
    );
  }
}

class _GroupedCard extends StatelessWidget {
  final MacosPalette palette;
  final List<Widget> children;

  const _GroupedCard({required this.palette, required this.children});

  @override
  Widget build(BuildContext context) {
    final divided = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        divided.add(Container(height: 0.6, margin: const EdgeInsets.only(left: 18), color: palette.divider));
      }
      divided.add(children[i]);
    }
    return Container(
      decoration: BoxDecoration(
        color: palette.cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.divider, width: 0.8),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: palette.isDark ? 0.18 : 0.03),
            blurRadius: 6,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: divided),
    );
  }
}

class _SettingLine extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget trailing;

  const _SettingLine({required this.title, this.subtitle, required this.trailing});

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: palette.primaryText)),
                if (subtitle != null) ...[
                  const SizedBox(height: 2.5),
                  Text(subtitle!, style: TextStyle(fontSize: 12.5, color: palette.secondaryText)),
                ],
              ],
            ),
          ),
          const SizedBox(width: 14),
          trailing,
        ],
      ),
    );
  }
}

class _InlineActionRow extends StatefulWidget {
  final String label;
  final Color accent;
  final VoidCallback onTap;

  const _InlineActionRow({required this.label, required this.accent, required this.onTap});

  @override
  State<_InlineActionRow> createState() => _InlineActionRowState();
}

class _InlineActionRowState extends State<_InlineActionRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          color: _hovered ? palette.controlHover : Colors.transparent,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          alignment: Alignment.centerLeft,
          child: Text(
            widget.label,
            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: widget.accent),
          ),
        ),
      ),
    );
  }
}

class _ThemePreviewCard extends StatefulWidget {
  final String label;
  final bool selected;
  final Color windowBg;
  final Color sidebarBg;
  final Color accent;
  final bool splitHalf;
  final VoidCallback onTap;

  const _ThemePreviewCard({
    required this.label,
    required this.selected,
    required this.windowBg,
    required this.sidebarBg,
    required this.accent,
    required this.onTap,
    this.splitHalf = false,
  });

  @override
  State<_ThemePreviewCard> createState() => _ThemePreviewCardState();
}

class _ThemePreviewCardState extends State<_ThemePreviewCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              height: 82,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: widget.selected
                      ? palette.accent
                      : _hovered
                          ? palette.secondaryText.withValues(alpha: 0.45)
                          : palette.divider,
                  width: widget.selected ? 2.5 : 1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: palette.isDark ? 0.28 : 0.08),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: widget.splitHalf
                  ? Row(
                      children: [
                        Expanded(child: Container(color: const Color(0xFFFFFFFF))),
                        Expanded(child: Container(color: const Color(0xFF1C1C1F))),
                      ],
                    )
                  : Row(
                      children: [
                        Container(
                          width: 36,
                          color: widget.sidebarBg,
                          padding: const EdgeInsets.all(6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Row(
                                children: [
                                  CircleAvatar(radius: 2.3, backgroundColor: Color(0xFFFF5F57)),
                                  SizedBox(width: 2.5),
                                  CircleAvatar(radius: 2.3, backgroundColor: Color(0xFFFEBC2E)),
                                  SizedBox(width: 2.5),
                                  CircleAvatar(radius: 2.3, backgroundColor: Color(0xFF28C840)),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Container(height: 5.5, decoration: BoxDecoration(color: widget.accent, borderRadius: BorderRadius.circular(2))),
                              const SizedBox(height: 4.5),
                              Container(height: 4.5, width: 18, decoration: BoxDecoration(color: Colors.grey.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(2))),
                              const SizedBox(height: 4.5),
                              Container(height: 4.5, width: 15, decoration: BoxDecoration(color: Colors.grey.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(2))),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Container(
                            color: widget.windowBg,
                            padding: const EdgeInsets.all(7),
                            child: Column(
                              children: [
                                Row(
                                  children: [
                                    Expanded(child: Container(height: 20, decoration: BoxDecoration(color: widget.accent.withValues(alpha: 0.22), borderRadius: BorderRadius.circular(3.5)))),
                                    const SizedBox(width: 4),
                                    Expanded(child: Container(height: 20, decoration: BoxDecoration(color: Colors.pink.withValues(alpha: 0.22), borderRadius: BorderRadius.circular(3.5)))),
                                  ],
                                ),
                                const SizedBox(height: 4.5),
                                Row(
                                  children: [
                                    Expanded(child: Container(height: 20, decoration: BoxDecoration(color: Colors.purple.withValues(alpha: 0.22), borderRadius: BorderRadius.circular(3.5)))),
                                    const SizedBox(width: 4),
                                    Expanded(child: Container(height: 20, decoration: BoxDecoration(color: Colors.teal.withValues(alpha: 0.22), borderRadius: BorderRadius.circular(3.5)))),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
            const SizedBox(height: 8),
            Text(
              widget.label,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w400,
                color: widget.selected ? palette.accent : palette.primaryText,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShortcutLine extends StatelessWidget {
  final String label;
  final List<String> keys;

  const _ShortcutLine({required this.label, required this.keys});

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: TextStyle(fontSize: 14.5, color: palette.primaryText)),
          ),
          Wrap(
            spacing: 6,
            children: keys.map((k) {
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                decoration: BoxDecoration(
                  color: palette.controlFill,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: palette.divider, width: 0.8),
                ),
                child: Text(
                  k,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: palette.primaryText,
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}
