import 'dart:io';
import 'dart:math';

import 'package:aves/app_mode.dart';
import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/favourites.dart';
import 'package:aves/model/selection.dart';
import 'package:aves/model/source/collection_lens.dart';
import 'package:aves/services/common/services.dart';
import 'package:aves/services/intent_service.dart';
import 'package:aves/widgets/collection/entry_set_action_delegate.dart';
import 'package:aves/widgets/collection/grid/list_details.dart';
import 'package:aves/widgets/collection/grid/list_details_theme.dart';
import 'package:aves/widgets/common/grid/scaling.dart';
import 'package:aves/widgets/common/providers/viewer_entry_provider.dart';
import 'package:aves/widgets/common/thumbnail/decorated.dart';
import 'package:aves/widgets/common/thumbnail/notifications.dart';
import 'package:aves/widgets/desktop/macos_drag_controller.dart';
import 'package:aves/widgets/desktop/macos_ui.dart';
import 'package:aves/widgets/viewer/action/entry_action_delegate.dart';
import 'package:aves/widgets/viewer/hero.dart';
import 'package:aves_model/aves_model.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class const InteractiveTile({
  super.key,
  required final CollectionLens collection,
  required final AvesEntry entry,
  required final double thumbnailExtent,
  required final TileLayout tileLayout,
  final ValueNotifier<bool>? isScrollingNotifier,
}) extends StatelessWidget {
  static AvesEntry? _lastDesktopAnchor;

  @override
  Widget build(BuildContext context) {
    Widget child = InkWell(
      onTap: () {
        final appMode = context.read<ValueNotifier<AppMode>>().value;
        switch (appMode) {
          case .main:
            final selection = context.read<Selection<AvesEntry>>();
            if (Platform.isMacOS) {
              final isMeta = HardwareKeyboard.instance.isMetaPressed;
              final isShift = HardwareKeyboard.instance.isShiftPressed;
              if (isMeta) {
                selection.select();
                selection.toggleSelection(entry);
                _lastDesktopAnchor = entry;
                return;
              }
              if (isShift && _lastDesktopAnchor != null) {
                final entries = collection.sortedEntries;
                final a = entries.indexOf(_lastDesktopAnchor!);
                final b = entries.indexOf(entry);
                if (a != -1 && b != -1) {
                  selection.select();
                  selection.addToSelection(entries.sublist(min(a, b), max(a, b) + 1));
                  return;
                }
              }
            }
            _lastDesktopAnchor = entry;
            if (selection.isSelecting) {
              selection.toggleSelection(entry);
            } else {
              OpenViewerNotification(entry).dispatch(context);
            }
          case .pickSingleMediaExternal:
            IntentService.submitPickedItems([entry.uri]);
          case .pickMultipleMediaExternal:
            final selection = context.read<Selection<AvesEntry>>();
            selection.toggleSelection(entry);
          case .pickFilteredMediaInternal:
          case .pickUnfilteredMediaInternal:
            Navigator.maybeOf(context)?.pop<AvesEntry>(entry);
          default:
            break;
        }
      },
      child: MetaData(
        metaData: ScalerMetadata(entry),
        child: Tile(
          entry: entry,
          thumbnailExtent: thumbnailExtent,
          tileLayout: tileLayout,
          selectable: true,
          highlightable: true,
          isScrollingNotifier: isScrollingNotifier,
          heroTagger: Platform.isMacOS ? null : () => EntryHeroInfo(collection, entry).tag,
        ),
      ),
    );

    if (Platform.isMacOS) {
      final isSelecting = context.select<Selection<AvesEntry>, bool>((s) => s.isSelecting);
      final isSelected = context.select<Selection<AvesEntry>, bool>((s) => s.isSelected({entry}));
      final draggedEntries = (isSelecting && isSelected) ? context.read<Selection<AvesEntry>>().selectedItems.toList() : [entry];

      final tileBaseChild = child;
      child = Builder(
        builder: (tileCtx) {
          return Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (details) {
              if (details.kind != PointerDeviceKind.mouse || details.buttons != kPrimaryButton) return;
              if (HardwareKeyboard.instance.isShiftPressed) return;
              final box = tileCtx.findRenderObject() as RenderBox?;
              final originSize = (box != null && box.hasSize) ? box.size : Size.square(thumbnailExtent);
              MacosDesktopDragController.instance.armDrag(
                draggedEntries,
                details.position,
                originSize: originSize,
              );
            },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onSecondaryTapUp: (details) => _showDesktopContextMenu(context, details.globalPosition),
            child: tileBaseChild,
              ),
            ),
          );
        },
      );
    }

    return child;
  }

  Future<void> _showDesktopContextMenu(BuildContext context, Offset globalPosition) async {
    final isFav = favourites.isFavourite(entry);
    final selection = context.read<Selection<AvesEntry>>();
    final isSelected = selection.isSelected({entry});
    final isBatch = selection.isSelecting && isSelected && selection.selectedItemCount > 1;

    final chosen = await showMacosContextMenu<String>(
      context: context,
      position: globalPosition,
      minWidth: 215,
      items: [
        if (isBatch) MacosMenuHeader('已选 ${selection.selectedItemCount} 项'),
        if (!isBatch) ...[
          const MacosMenuItem(value: 'open', label: '查看大图', icon: Icons.open_in_full_rounded, shortcut: 'Space'),
          MacosMenuItem(value: 'fav', label: isFav ? '取消收藏' : '收藏', icon: isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded, shortcut: 'F'),
          MacosMenuItem(value: 'select', label: isSelected ? '取消选中' : '选中', icon: isSelected ? Icons.check_box_outlined : Icons.check_box_outline_blank_rounded),
          const MacosMenuDivider(),
        ],
        const MacosMenuItem(value: 'move', label: '移动到相册...', icon: Icons.drive_file_move_outlined),
        const MacosMenuItem(value: 'copy', label: '复制到相册...', icon: Icons.copy_rounded),
        if (!isBatch) const MacosMenuItem(value: 'rename', label: '重命名...', icon: Icons.drive_file_rename_outline_rounded),
        const MacosMenuItem(value: 'tags', label: '编辑标签...', icon: Icons.label_outline_rounded),
        const MacosMenuItem(value: 'rating', label: '评分...', icon: Icons.star_outline_rounded),
        const MacosMenuItem(value: 'rotate', label: '顺时针旋转 90°', icon: Icons.rotate_right_rounded, shortcut: 'R'),
        const MacosMenuItem(value: 'flip', label: '水平翻转', icon: Icons.flip_rounded),
        if (!isBatch) ...[
          const MacosMenuDivider(),
          const MacosMenuItem(value: 'finder', label: '在访达中显示', icon: Icons.folder_open_rounded),
          const MacosMenuItem(value: 'copy_path', label: '复制文件路径', icon: Icons.link_rounded),
        ],
        const MacosMenuDivider(),
        const MacosMenuItem(value: 'delete', label: '移到废纸篓', icon: Icons.delete_outline_rounded, shortcut: '⌘⌫', destructive: true),
      ],
    );

    if (chosen == null || !context.mounted) return;
    if (isBatch) {
      final setDelegate = EntrySetActionDelegate();
      switch (chosen) {
        case 'move':
          setDelegate.onActionSelected(context, EntrySetAction.move);
        case 'copy':
          setDelegate.onActionSelected(context, EntrySetAction.copy);
        case 'tags':
          setDelegate.onActionSelected(context, EntrySetAction.editTags);
        case 'rating':
          setDelegate.onActionSelected(context, EntrySetAction.editRating);
        case 'rotate':
          setDelegate.onActionSelected(context, EntrySetAction.rotateCW);
        case 'flip':
          setDelegate.onActionSelected(context, EntrySetAction.flip);
        case 'delete':
          setDelegate.onActionSelected(context, EntrySetAction.delete);
      }
      return;
    }

    final delegate = EntryActionDelegate(entry, entry, collection);
    switch (chosen) {
      case 'open':
        OpenViewerNotification(entry).dispatch(context);
      case 'fav':
        if (isFav) {
          await favourites.removeEntries({entry});
        } else {
          await favourites.add({entry});
        }
      case 'select':
        selection.toggleSelection(entry);
      case 'move':
        delegate.onActionSelected(context, EntryAction.move);
      case 'copy':
        delegate.onActionSelected(context, EntryAction.copy);
      case 'rename':
        delegate.onActionSelected(context, EntryAction.rename);
      case 'tags':
        delegate.onActionSelected(context, EntryAction.editTags);
      case 'rating':
        delegate.onActionSelected(context, EntryAction.editRating);
      case 'rotate':
        delegate.onActionSelected(context, EntryAction.rotateCW);
      case 'flip':
        delegate.onActionSelected(context, EntryAction.flip);
      case 'finder':
        await appService.shareSingle(entry.uri, entry.mimeType);
      case 'copy_path':
        await appService.copyToClipboard(text: entry.path ?? entry.uri);
      case 'delete':
        delegate.onActionSelected(context, EntryAction.delete);
    }
  }
}

class const Tile({
  super.key,
  required final AvesEntry entry,
  required final double thumbnailExtent,
  required final TileLayout tileLayout,
  final bool selectable = false,
  final bool highlightable = false,
  final ValueNotifier<bool>? isScrollingNotifier,
  final Object? Function()? heroTagger,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    switch (tileLayout) {
      case .mosaic:
      case .grid:
      case .calendar:
        return _buildThumbnail();
      case .list:
        return Row(
          crossAxisAlignment: .stretch,
          children: [
            SizedBox.square(
              dimension: context.select<EntryListDetailsThemeData, double>((v) => v.extent),
              child: _buildThumbnail(),
            ),
            Expanded(
              child: EntryListDetails(
                entry: entry,
              ),
            ),
          ],
        );
    }
  }

  Widget _buildThumbnail() => DecoratedThumbnail(
    entry: entry,
    tileExtent: thumbnailExtent,
    isMosaic: tileLayout == .mosaic,
    // when the user is scrolling faster than we can retrieve the thumbnails,
    // the retrieval task queue can pile up for thumbnails that got disposed
    // in this case we pause the image retrieval task to get it out of the queue
    cancellableNotifier: isScrollingNotifier,
    selectable: selectable,
    highlightable: highlightable,
    heroTagger: heroTagger,
    // do not use a hero placeholder but hide the thumbnail matching the viewer entry,
    // so that it can hero out on an entry and come back with a hero to a different entry
    heroPlaceholderBuilder: (context, heroSize, child) => child,
    imageDecorator: (context, child) {
      return Selector<ViewerEntryNotifier, bool>(
        selector: (context, v) => v.value == entry,
        builder: (context, isViewerEntry, child) {
          return Visibility.maintain(
            visible: !isViewerEntry,
            child: child!,
          );
        },
        child: child,
      );
    },
  );
}
