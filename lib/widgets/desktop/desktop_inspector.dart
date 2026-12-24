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

/// Right-hand inspector styled after Apple Photos' info pane:
/// Neutral canvas, rounded preview card, metadata rows, and blue action icons.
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
    return '${d.year}年${d.month}月${d.day}日 ${pad(d.hour)}:${pad(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    final item = entry;

    return Container(
      width: 304,
      color: palette.canvasBg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 64,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: palette.divider, width: 0.5)),
            ),
            child: Row(
              children: [
                Text(
                  '信息',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: palette.primaryText),
                ),
                const Spacer(),
                MacosToolbarButton(
                  icon: Icons.close_rounded,
                  tooltip: '关闭信息栏 (⌘I)',
                  size: 24,
                  onPressed: onClose,
                ),
              ],
            ),
          ),

          Expanded(
            child: item == null
                ? Center(
                    child: Text(
                      '选择一张照片以查看信息',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13.5, color: palette.secondaryText),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
                    children: [
                      Text(
                        item.bestTitle ?? (item.path != null ? p.basename(item.path!) : '未命名'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: palette.primaryText),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _formatDate(item.bestDate?.millisecondsSinceEpoch),
                        style: TextStyle(fontSize: 13.5, color: palette.secondaryText),
                      ),
                      const SizedBox(height: 12),

                      AspectRatio(
                        aspectRatio: item.displayAspectRatio > 0 ? item.displayAspectRatio : 1.0,
                        child: Container(
                          constraints: const BoxConstraints(maxHeight: 220),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: palette.divider, width: 0.5),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: ThumbnailImage(
                              entry: item,
                              extent: 240,
                              devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
                              isMosaic: false,
                              fit: BoxFit.contain,
                            ),
                          ),
                        ),
                      ),

                      const SizedBox(height: 14),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          _circleAction(
                            palette,
                            icon: favourites.isFavourite(item) ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                            tooltip: favourites.isFavourite(item) ? '取消收藏' : '添加到个人收藏',
                            onTap: () async {
                              if (favourites.isFavourite(item)) {
                                await favourites.removeEntries({item});
                              } else {
                                await favourites.add({item});
                              }
                            },
                          ),
                          _circleAction(
                            palette,
                            icon: Icons.rotate_right_rounded,
                            tooltip: '顺时针旋转 90°',
                            onTap: () => EntryActionDelegate(item, item, collection).onActionSelected(context, EntryAction.rotateCW),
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

                      const SizedBox(height: 16),
                      Container(height: 0.5, color: palette.divider),
                      const SizedBox(height: 14),

                      _metaRow(palette, '尺寸', '${item.displaySize.width.round()} × ${item.displaySize.height.round()}'),
                      _metaRow(palette, '大小', _formatSize(item.sizeBytes)),
                      _metaRow(palette, '格式', item.mimeType.split('/').last.toUpperCase()),
                      if (item.directory != null) _metaRow(palette, '相簿', p.basename(item.directory!)),
                      if (item.rating > 0) _metaRow(palette, '评分', '★' * item.rating),

                      if (item.tags.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text('标签', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: palette.secondaryText)),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 5,
                          runSpacing: 5,
                          children: item.tags.map((tag) {
                            return Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                color: palette.controlFill,
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(tag, style: TextStyle(fontSize: 11, color: palette.primaryText)),
                            );
                          }).toList(),
                        ),
                      ],

                      if (item.path != null) ...[
                        const SizedBox(height: 14),
                        Text('路径', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: palette.secondaryText)),
                        const SizedBox(height: 4),
                        SelectableText(
                          item.path!,
                          style: TextStyle(fontSize: 10.5, color: palette.secondaryText, height: 1.45),
                        ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _circleAction(MacosPalette palette, {required IconData icon, required String tooltip, required VoidCallback onTap}) {
    return Tooltip(
      message: tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: palette.controlFill,
            ),
            child: Icon(icon, size: 20, color: palette.accent),
          ),
        ),
      ),
    );
  }

  Widget _metaRow(MacosPalette palette, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 56, child: Text(label, style: TextStyle(fontSize: 13.5, color: palette.secondaryText))),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 13.5,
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
