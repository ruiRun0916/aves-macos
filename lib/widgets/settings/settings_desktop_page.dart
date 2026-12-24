import 'package:aves/model/settings/settings.dart';
import 'package:aves/model/source/collection_source.dart';
import 'package:aves/services/common/services.dart';
import 'package:aves/services/macos/macos_folder_manager.dart';
import 'package:aves/widgets/settings/settings_definition.dart';
import 'package:aves/widgets/settings/settings_page.dart';
import 'package:aves_model/aves_model.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

class SettingsDesktopPage extends StatefulWidget {
  const SettingsDesktopPage({super.key});

  @override
  State<SettingsDesktopPage> createState() => _SettingsDesktopPageState();
}

class _SettingsDesktopPageState extends State<SettingsDesktopPage> {
  static const String _foldersKey = '__macos_folders__';

  String _selectedKey = _foldersKey;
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

  Future<void> _reloadLibrary() async {
    final source = context.read<CollectionSource>();
    await localMediaDb.clearEntries();
    source.clearEntries();
    await source.init(scope: CollectionSource.fullScope);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final sections = SettingsPage.sections;
    final selectedSection = sections.where((s) => s.key == _selectedKey).firstOrNull;

    return Scaffold(
      backgroundColor: cs.surface,
      body: Column(
        children: [
          // Desktop Top Bar with explicit Back Arrow + Search
          Container(
            height: 52,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: cs.surfaceContainerLow,
              border: Border(bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.45))),
            ),
            child: Row(
              children: [
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    minimumSize: const Size(0, 32),
                  ),
                  onPressed: () => Navigator.maybeOf(context)?.pop(),
                  icon: const Icon(Icons.arrow_back_rounded, size: 16),
                  label: const Text('返回图库', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                ),
                const SizedBox(width: 14),
                Text(
                  '设置',
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                SizedBox(
                  width: 220,
                  height: 32,
                  child: TextField(
                    controller: _searchController,
                    onChanged: (v) => setState(() => _searchQuery = v.trim().toLowerCase()),
                    style: const TextStyle(fontSize: 12.5),
                    decoration: InputDecoration(
                      hintText: '筛选设置项...',
                      hintStyle: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                      prefixIcon: Icon(Icons.search_rounded, size: 16, color: cs.onSurfaceVariant),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              padding: EdgeInsets.zero,
                              icon: const Icon(Icons.close_rounded, size: 14),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _searchQuery = '');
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
              ],
            ),
          ),

          // Master-Detail 2-Column Body
          Expanded(
            child: Row(
              children: [
                // Left Category Sidebar
                Container(
                  width: 230,
                  color: cs.surfaceContainerLow,
                  child: ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                    children: [
                      _categoryTile(
                        context: context,
                        icon: const Icon(Icons.folder_special_rounded, size: 18),
                        title: '文件夹与图库',
                        selected: _selectedKey == _foldersKey,
                        onTap: () => setState(() => _selectedKey = _foldersKey),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
                        child: Divider(height: 1, color: cs.outlineVariant.withValues(alpha: 0.4)),
                      ),
                      ...sections.map((section) {
                        final isSelected = _selectedKey == section.key;
                        return _categoryTile(
                          context: context,
                          icon: Transform.scale(scale: 0.85, child: section.icon(context)),
                          title: section.title(context),
                          selected: isSelected,
                          onTap: () => setState(() => _selectedKey = section.key),
                        );
                      }),
                    ],
                  ),
                ),
                VerticalDivider(width: 1, thickness: 1, color: cs.outlineVariant.withValues(alpha: 0.45)),

                // Right Content Panel
                Expanded(
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 760),
                      child: _selectedKey == _foldersKey || selectedSection == null
                          ? _buildFoldersPanel(context)
                          : _buildSectionPanel(context, selectedSection),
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
            return SegmentedButton<AvesThemeBrightness>(
              segments: const [
                ButtonSegment(value: AvesThemeBrightness.light, icon: Icon(Icons.light_mode_rounded, size: 16), label: Text('浅色')),
                ButtonSegment(value: AvesThemeBrightness.dark, icon: Icon(Icons.dark_mode_rounded, size: 16), label: Text('深色')),
                ButtonSegment(value: AvesThemeBrightness.black, icon: Icon(Icons.nights_stay_rounded, size: 16), label: Text('纯黑')),
                ButtonSegment(value: AvesThemeBrightness.system, icon: Icon(Icons.brightness_auto_rounded, size: 16), label: Text('跟随系统')),
              ],
              selected: {current},
              onSelectionChanged: (sel) => settings.themeBrightness = sel.first,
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
