import 'dart:io';

import 'package:aves/model/selection.dart';
import 'package:aves/theme/durations.dart';
import 'package:aves/theme/icons.dart';
import 'package:aves/widgets/common/identity/icons/overlay.dart';
import 'package:aves/widgets/desktop/macos_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class const GridItemSelectionOverlay<T>({
  super.key,
  required final T item,
  final BorderRadius? borderRadius,
  final EdgeInsets? padding,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final duration = context.select<DurationsData, Duration>((v) => v.formTransition);
    final isSelecting = context.select<Selection<T>, bool>((selection) => selection.isSelecting);
    final selectableCount = context.select<Selection<T>, int>((selection) => selection.countSelectable({item}));
    return AnimatedSwitcher(
      duration: duration,
      child: isSelecting
          ? Selector<Selection<T>, double>(
              selector: (context, selection) => selection.countSelected({item}).toDouble() / selectableCount,
              builder: (context, selectedRatio, child) {
                return AnimatedContainer(
                  alignment: .topEnd,
                  padding: padding,
                  decoration: _buildDecoration(context, selectedRatio),
                  duration: duration,
                  child: AnimatedSwitcher(
                    duration: duration,
                    switchInCurve: Curves.easeOutBack,
                    switchOutCurve: Curves.easeOutBack,
                    transitionBuilder: (child, animation) => ScaleTransition(
                      scale: animation,
                      child: child,
                    ),
                    child: Platform.isMacOS
                        ? _MacosSelectionBadge(
                            key: ValueKey(selectedRatio == 1),
                            selected: selectedRatio == 1,
                          )
                        : OverlayIcon(
                            key: ValueKey(selectedRatio == 1),
                            icon: selectedRatio == 1 ? AIcons.selected : AIcons.unselected,
                            margin: EdgeInsets.zero,
                          ),
                  ),
                );
              },
            )
          : const SizedBox(),
    );
  }

  Decoration _buildDecoration(BuildContext context, double selectedRatio) {
    switch (selectedRatio) {
      case 0:
        return BoxDecoration(
          // define transparency to lerp to target color when selected
          color: Colors.transparent,
          borderRadius: borderRadius,
        );
      case 1:
        if (Platform.isMacOS) {
          final accent = MacosPalette.of(context).accent;
          return BoxDecoration(
            color: accent.withValues(alpha: 0.14),
            border: Border.all(color: accent, width: 2.5),
            borderRadius: borderRadius,
          );
        }
        return BoxDecoration(
          color: _getSelectionColor(context),
          borderRadius: borderRadius,
        );
      default:
        final selectedColor = _getSelectionColor(context);
        const unselectedColor = Colors.transparent;
        return BoxDecoration(
          gradient: LinearGradient(
            begin: const Alignment(-.1, -.1),
            end: const Alignment(.1, .1),
            colors: [selectedColor, selectedColor, unselectedColor, unselectedColor],
            stops: const [0, .5, .5, 1],
            tileMode: TileMode.repeated,
          ),
          borderRadius: borderRadius,
        );
    }
  }

  Color _getSelectionColor(BuildContext context) => Theme.of(context).colorScheme.primary.withValues(alpha: .6);
}

class _MacosSelectionBadge extends StatelessWidget {
  final bool selected;

  const _MacosSelectionBadge({super.key, required this.selected});

  @override
  Widget build(BuildContext context) {
    final accent = MacosPalette.of(context).accent;
    return Container(
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? accent : Colors.black.withValues(alpha: 0.32),
        border: Border.all(color: Colors.white, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 4,
          ),
        ],
      ),
      child: selected ? const Icon(Icons.check_rounded, size: 13, color: Colors.white) : null,
    );
  }
}
