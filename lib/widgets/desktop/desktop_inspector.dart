import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/entry/extensions/props.dart';
import 'package:aves/model/favourites.dart';
import 'package:aves/model/source/collection_lens.dart';
import 'package:aves/services/common/services.dart';
import 'package:aves/widgets/common/thumbnail/image.dart';
import 'package:aves/widgets/desktop/macos_ui.dart';
import 'package:aves/widgets/viewer/action/entry_action_delegate.dart';
import 'package:aves_model/aves_model.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// Right-hand Inspector modeled after Apple Photos' Info pane:
/// - Unified 52pt header matching the toolbar
/// - Live updates when favorite, tags, rating, or rotation change
/// - Supports both single-photo detail inspection and multi-photo summary
class DesktopInspectorPanel extends StatelessWidget {
  final AvesEntry? entry;
  final Set<AvesEntry> selectedEntries;
  final CollectionLens? collection;
  final VoidCallback onClose;

  const DesktopInspectorPanel({
    super.key,
    required this.entry,
    this.selectedEntries = const {},
    required this.collection,
    required this.onClose,
  });

  String _formatSize(int? bytes) {
    if (bytes == null || bytes <= 0) return '—';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  String _formatDate(int? millis) {
    if (millis == null || millis <= 0) return '—';
    final d = DateTime.fromMillisecondsSinceEpoch(millis);
    String pad(int n) => n.toString().padLeft(2, '0');
    return '${d.year}年${d.month}月${d.day}日 ${pad(d.hour)}:${pad(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    final isMulti = selectedEntries.length > 1;
    final item = entry;

    return Container(
      width: 286,
      color: palette.sidebarBg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Unified 52pt header
          Container(
            height: 52,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: palette.divider, width: 0.6)),
            ),
            child: Row(
              children: [
                Text(
                  '信息',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: palette.primaryText),
                ),
                const Spacer(),
                MacosToolbarButton(
                  icon: Icons.close_rounded,
                  tooltip: '关闭信息栏 (⌘I)',
                  size: 26,
                  onPressed: onClose,
                ),
              ],
            ),
          ),

          Expanded(
            child: isMulti
                ? _buildMultiSummary(context, palette)
                : item == null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.info_outline_rounded, size: 32, color: palette.secondaryText.withValues(alpha: 0.45)),
                              const SizedBox(height: 10),
                              Text(
                                '单击任意照片以查看信息',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 13, color: palette.secondaryText),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListenableBuilder(
                        listenable: Listenable.merge([favourites, item.metadataChangeNotifier]),
                        builder: (context, _) => _buildSingleDetail(context, palette, item),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildMultiSummary(BuildContext context, MacosPalette palette) {
    final totalBytes = selectedEntries.fold<int>(0, (sum, e) => sum + (e.sizeBytes ?? 0));
    final favCount = selectedEntries.where(favourites.isFavourite).length;
    final preview = selectedEntries.take(4).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        Text(
          '已选 ${selectedEntries.length} 张照片',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: palette.primaryText),
        ),
        const SizedBox(height: 3),
        Text(
          '共 ${_formatSize(totalBytes)}',
          style: TextStyle(
            fontSize: 12.5,
            fontFeatures: const [FontFeature.tabularFigures()],
            color: palette.secondaryText,
          ),
        ),
        const SizedBox(height: 14),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 4,
          crossAxisSpacing: 4,
          children: preview.map((e) {
            return ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: ThumbnailImage(
                entry: e,
                extent: 120,
                devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
                isMosaic: false,
                fit: BoxFit.cover,
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 16),
        Container(height: 0.6, color: palette.divider),
        const SizedBox(height: 14),
        _metaRow(palette, '数量', '${selectedEntries.length} 项'),
        _metaRow(palette, '总大小', _formatSize(totalBytes)),
        _metaRow(palette, '已收藏', '$favCount 项'),
      ],
    );
  }

  Widget _buildSingleDetail(BuildContext context, MacosPalette palette, AvesEntry item) {
    final isFav = favourites.isFavourite(item);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: [
        // Preview thumbnail card
        Container(
          constraints: const BoxConstraints(maxHeight: 200),
          decoration: BoxDecoration(
            color: palette.isDark ? Colors.black26 : Colors.black.withValues(alpha: 0.03),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: palette.divider, width: 0.6),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(7.5),
            child: AspectRatio(
              aspectRatio: (item.displayAspectRatio > 0 ? item.displayAspectRatio : 1.0).clamp(0.65, 2.2),
              child: ThumbnailImage(
                entry: item,
                extent: 260,
                devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
                isMosaic: false,
                fit: BoxFit.contain,
              ),
            ),
          ),
        ),

        const SizedBox(height: 12),
        Text(
          item.bestTitle ?? (item.path != null ? p.basename(item.path!) : '未命名'),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: palette.primaryText, height: 1.25),
        ),
        const SizedBox(height: 3),
        Text(
          _formatDate(item.bestDate?.millisecondsSinceEpoch),
          style: TextStyle(
            fontSize: 12,
            fontFeatures: const [FontFeature.tabularFigures()],
            color: palette.secondaryText,
          ),
        ),

        const SizedBox(height: 12),

        // Quick action row
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _circleAction(
              palette,
              icon: isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
              iconColor: isFav ? const Color(0xFFFF3B30) : palette.accent,
              tooltip: isFav ? '取消收藏 (F)' : '添加到个人收藏 (F)',
              onTap: () async {
                if (isFav) {
                  await favourites.removeEntries({item});
                } else {
                  await favourites.add({item});
                }
              },
            ),
            _circleAction(
              palette,
              icon: Icons.rotate_right_rounded,
              tooltip: '顺时针旋转 90° (R)',
              onTap: () => EntryActionDelegate(item, item, collection).onActionSelected(context, EntryAction.rotateCW),
            ),
            _circleAction(
              palette,
              icon: Icons.label_outline_rounded,
              tooltip: '编辑标签',
              onTap: () => EntryActionDelegate(item, item, collection).onActionSelected(context, EntryAction.editTags),
            ),
            _circleAction(
              palette,
              icon: Icons.folder_open_rounded,
              tooltip: '在访达中显示',
              onTap: () => appService.shareSingle(item.uri, item.mimeType),
            ),
            _circleAction(
              palette,
              icon: Icons.link_rounded,
              tooltip: '复制文件路径',
              onTap: () async {
                await appService.copyToClipboard(text: item.path ?? item.uri);
                if (context.mounted) showMacosToast(context, '已复制文件路径', icon: Icons.check_rounded);
              },
            ),
          ],
        ),

        const SizedBox(height: 14),
        Container(height: 0.6, color: palette.divider),
        const SizedBox(height: 12),

        _metaRow(palette, '分辨率', '${item.displaySize.width.round()} × ${item.displaySize.height.round()}'),
        _metaRow(palette, '大小', _formatSize(item.sizeBytes)),
        _metaRow(palette, '格式', item.mimeType.split('/').last.toUpperCase()),
        if (item.directory != null) _metaRow(palette, '相簿', p.basename(item.directory!)),
        if (item.rating > 0) _metaRow(palette, '评分', '★' * item.rating),

        if (item.tags.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text('标签', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: palette.secondaryText)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: item.tags.map((tag) {
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: palette.controlFill,
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(tag, style: TextStyle(fontSize: 11.5, color: palette.primaryText)),
              );
            }).toList(),
          ),
        ],

        if (item.path != null) ...[
          const SizedBox(height: 12),
          Text('文件路径', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: palette.secondaryText)),
          const SizedBox(height: 4),
          SelectableText(
            item.path!,
            style: TextStyle(fontSize: 11, color: palette.secondaryText, height: 1.45),
          ),
        ],
      ],
    );
  }

  Widget _circleAction(
    MacosPalette palette, {
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    Color? iconColor,
  }) {
    return MacosGlassCircleButton(
      icon: icon,
      tooltip: tooltip,
      size: 36,
      iconSize: 17,
      iconColor: iconColor ?? palette.accent,
      onPressed: onTap,
    );
  }

  Widget _metaRow(MacosPalette palette, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 52,
            child: Text(label, style: TextStyle(fontSize: 12.5, color: palette.secondaryText)),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 12.5,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: palette.primaryText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
