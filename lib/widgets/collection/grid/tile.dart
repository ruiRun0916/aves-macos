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
  static int? _lastTapEntryId;
  static DateTime? _lastTapAt;

  @override
  Widget build(BuildContext context) {
    Widget child = InkWell(
      onTap: () {
        final appMode = context.read<ValueNotifier<AppMode>>().value;
        switch (appMode) {
          case .main:
            final selection = context.read<Selection<AvesEntry>>();
            if (Platform.isMacOS) {
              final now = DateTime.now();
              final isMeta = HardwareKeyboard.instance.isMetaPressed;
              final isShift = HardwareKeyboard.instance.isShiftPressed;

              // Instant zero-delay double-click detection (no 300ms GestureDetector delay on single click!)
              final isDoubleClick = !isMeta &&
                  !isShift &&
                  _lastTapEntryId == entry.id &&
                  _lastTapAt != null &&
                  now.difference(_lastTapAt!) < const Duration(milliseconds: 360);

              if (isDoubleClick) {
                _lastTapEntryId = null;
                _lastTapAt = null;
                OpenViewerNotification(entry).dispatch(context);
                return;
              }

              _lastTapEntryId = entry.id;
              _lastTapAt = now;

              if (isMeta) {
                selection.toggleSelection(entry);
                if (selection.selectedItemCount == 0) {
                  selection.browse();
                }
                _lastDesktopAnchor = entry;
                return;
              }
              if (isShift && _lastDesktopAnchor != null) {
                final entries = collection.sortedEntries;
                final a = entries.indexOf(_lastDesktopAnchor!);
                final b = entries.indexOf(entry);
                if (a != -1 && b != -1) {
                  selection.addToSelection(entries.sublist(min(a, b), max(a, b) + 1));
                  return;
                }
              }

              // Authentic macOS Photos single-click: selects this photo immediately (updates Inspector & toolbar!)
              _lastDesktopAnchor = entry;
              selection.setSelection({entry});
              return;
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
      final tileBaseChild = child;
      child = _MacosTileMotionWrapper(
        entry: entry,
        thumbnailExtent: thumbnailExtent,
        onSecondaryTapUp: (ctx, pos) => _showDesktopContextMenu(ctx, pos),
        child: tileBaseChild,
      );
    }

    return child;
  }

  Future<void> _showDesktopContextMenu(BuildContext context, Offset globalPosition) async {
    final selection = context.read<Selection<AvesEntry>>();
    // Right-clicking an unselected photo automatically selects it, matching macOS Finder / Photos
    if (!selection.isSelected({entry})) {
      selection.setSelection({entry});
      _lastDesktopAnchor = entry;
    }

    final isFav = favourites.isFavourite(entry);
    final isBatch = selection.selectedItemCount > 1;

    final chosen = await showMacosContextMenu<String>(
      context: context,
      position: globalPosition,
      minWidth: 215,
      items: [
        if (isBatch) MacosMenuHeader('已选 ${selection.selectedItemCount} 项'),
        if (!isBatch) ...[
          const MacosMenuItem(value: 'open', label: '查看大图', icon: Icons.open_in_full_rounded, shortcut: 'Space'),
          MacosMenuItem(
            value: 'fav',
            label: isFav ? '取消收藏' : '添加到个人收藏',
            icon: isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            shortcut: 'F',
          ),
          const MacosMenuDivider(),
        ],
        const MacosMenuItem(value: 'move', label: '移动到相簿...', icon: Icons.drive_file_move_outlined),
        const MacosMenuItem(value: 'copy', label: '复制到相簿...', icon: Icons.copy_rounded),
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
          if (context.mounted) showMacosToast(context, '已取消收藏', icon: Icons.favorite_border_rounded);
        } else {
          await favourites.add({entry});
          if (context.mounted) showMacosToast(context, '已添加到个人收藏', icon: Icons.favorite_rounded);
        }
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
        if (context.mounted) showMacosToast(context, '已复制文件路径', icon: Icons.check_rounded);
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
    cancellableNotifier: isScrollingNotifier,
    selectable: selectable,
    highlightable: highlightable,
    heroTagger: heroTagger,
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

/// GPU-composited hover sheen + subtle tactile press animation + drag arming for macOS grid tiles.
class _MacosTileMotionWrapper extends StatefulWidget {
  final AvesEntry entry;
  final double thumbnailExtent;
  final void Function(BuildContext context, Offset globalPosition) onSecondaryTapUp;
  final Widget child;

  const _MacosTileMotionWrapper({
    required this.entry,
    required this.thumbnailExtent,
    required this.onSecondaryTapUp,
    required this.child,
  });

  @override
  State<_MacosTileMotionWrapper> createState() => _MacosTileMotionWrapperState();
}

class _MacosTileMotionWrapperState extends State<_MacosTileMotionWrapper> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (details) {
        if (details.kind != PointerDeviceKind.mouse || details.buttons != kPrimaryButton) return;
        setState(() => _pressed = true);
        if (HardwareKeyboard.instance.isShiftPressed) return;
        final selection = context.read<Selection<AvesEntry>>();
        final isSelected = selection.isSelecting && selection.isSelected({widget.entry});
        final draggedEntries = isSelected ? selection.selectedItems.toList() : [widget.entry];
        final box = context.findRenderObject() as RenderBox?;
        final originSize = (box != null && box.hasSize) ? box.size : Size.square(widget.thumbnailExtent);
        MacosDesktopDragController.instance.armDrag(
          draggedEntries,
          details.position,
          originSize: originSize,
        );
      },
      onPointerUp: (_) {
        if (_pressed) setState(() => _pressed = false);
      },
      onPointerCancel: (_) {
        if (_pressed) setState(() => _pressed = false);
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onSecondaryTapUp: (details) => widget.onSecondaryTapUp(context, details.globalPosition),
          child: AnimatedScale(
            scale: _pressed ? 0.98 : 1.0,
            duration: const Duration(milliseconds: 95),
            curve: Curves.easeOutCubic,
            child: Stack(
              fit: StackFit.passthrough,
              children: [
                widget.child,
                if (_hovered)
                  IgnorePointer(
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 110),
                      opacity: _hovered ? 1.0 : 0.0,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.06),
                        ),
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
