import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/entry/extensions/catalog.dart';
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

class DesktopInspectorPanel extends StatelessWidget {
  final AvesEntry? entry;
  final CollectionLens collection;
  final VoidCallback onClose;

  const DesktopInspectorPanel({
    super.key,
    required this.entry,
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
    return '${d.year}-${pad(d.month)}-${pad(d.day)} ${pad(d.hour)}:${pad(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    final item = entry;

    return Container(
      width: 256,
      color: palette.sidebarBg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: palette.divider)),
            ),
            child: Row(
              children: [
                Icon(Icons.info_outline_rounded, size: 15, color: palette.secondaryText),
                const SizedBox(width: 6),
                Text(
                  '图片信息',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: palette.primaryText,
                  ),
                ),
                const Spacer(),
                MacosToolbarButton(
                  icon: Icons.close_rounded,
                  tooltip: '隐藏信息栏 (⌘I)',
                  size: 22,
                  onPressed: onClose,
                ),
              ],
            ),
          ),

          Expanded(
            child: item == null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        '选择或用方向键聚焦一张图片\n以查看详细信息',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: palette.secondaryText, height: 1.5),
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      // Preview Card
                      Container(
                        height: 170,
                        decoration: BoxDecoration(
                          color: palette.controlFill,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: palette.divider),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(7),
                          child: ThumbnailImage(
                            entry: item,
                            extent: 220,
                            devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
                            isMosaic: false,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Filename
                      Text(
                        item.bestTitle ?? (item.path != null ? p.basename(item.path!) : '未命名'),
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: palette.primaryText,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${item.mimeType.split('/').last.toUpperCase()}  ·  ${item.displaySize.width.round()} × ${item.displaySize.height.round()}',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          color: palette.secondaryText,
                        ),
                      ),

                      const SizedBox(height: 12),
                      // Quick Actions Row
                      Row(
                        children: [
                          _quickBtn(
                            context,
                            icon: favourites.isFavourite(item) ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                            tooltip: favourites.isFavourite(item) ? '取消收藏' : '收藏',
                            active: favourites.isFavourite(item),
                            onTap: () async {
                              if (favourites.isFavourite(item)) {
                                await favourites.removeEntries({item});
                              } else {
                                await favourites.add({item});
                              }
                            },
                          ),
                          const SizedBox(width: 6),
                          _quickBtn(
                            context,
                            icon: Icons.rotate_right_rounded,
                            tooltip: '顺时针旋转 90°',
                            onTap: () => EntryActionDelegate(item, item, collection).onActionSelected(context, EntryAction.rotateCW),
                          ),
                          const SizedBox(width: 6),
                          _quickBtn(
                            context,
                            icon: Icons.folder_open_rounded,
                            tooltip: '在访达中显示',
                            onTap: () => appService.shareSingle(item.uri, item.mimeType),
                          ),
                          const SizedBox(width: 6),
                          _quickBtn(
                            context,
                            icon: Icons.link_rounded,
                            tooltip: '复制文件路径',
                            onTap: () async {
                              await appService.copyToClipboard(text: item.path ?? item.uri);
                              if (context.mounted) {
                                showMacosToast(context, '已复制文件路径', icon: Icons.check_rounded);
                              }
                            },
                          ),
                        ],
                      ),

                      const SizedBox(height: 16),
                      Container(height: 1, color: palette.divider),
                      const SizedBox(height: 12),

                      // Metadata Rows
                      _metaRow(palette, '分辨率', '${item.displaySize.width.round()} × ${item.displaySize.height.round()} px'),
                      _metaRow(palette, '体积', _formatSize(item.sizeBytes)),
                      _metaRow(palette, '格式', item.mimeType),
                      _metaRow(palette, '日期', _formatDate(item.bestDate?.millisecondsSinceEpoch)),
                      if (item.directory != null) _metaRow(palette, '相册', p.basename(item.directory!)),
                      if (item.rating > 0) _metaRow(palette, '评分', '★' * item.rating),

                      if (item.tags.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          '标签',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: palette.secondaryText),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 5,
                          runSpacing: 5,
                          children: item.tags.map((tag) {
                            return Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: palette.controlFill,
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                '#$tag',
                                style: TextStyle(fontSize: 11, color: palette.primaryText),
                              ),
                            );
                          }).toList(),
                        ),
                      ],

                      if (item.path != null) ...[
                        const SizedBox(height: 14),
                        Text(
                          '路径',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: palette.secondaryText),
                        ),
                        const SizedBox(height: 4),
                        SelectableText(
                          item.path!,
                          style: TextStyle(fontSize: 10.5, color: palette.secondaryText, height: 1.4),
                        ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _quickBtn(
    BuildContext context, {
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    bool active = false,
  }) {
    final palette = MacosPalette.of(context);
    return Expanded(
      child: Container(
        height: 28,
        decoration: BoxDecoration(
          color: active ? palette.selectedBg : palette.controlFill,
          borderRadius: BorderRadius.circular(6),
        ),
        child: MacosToolbarButton(
          icon: icon,
          tooltip: tooltip,
          active: active,
          size: 28,
          onPressed: onTap,
        ),
      ),
    );
  }

  Widget _metaRow(MacosPalette palette, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 52,
            child: Text(
              label,
              style: TextStyle(fontSize: 11.5, color: palette.secondaryText),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 11.5,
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
