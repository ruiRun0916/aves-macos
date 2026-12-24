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
    // Authentic Apple macOS Photos selection rendering:
    // - Unselected tiles stay 100% clean (no dark circles cluttering the art)
    // - Selected tile shows a crisp 3px Apple Blue outline
    // - Multi-select (2+ items) additionally shows a sleek blue checkmark badge in top-right
    if (Platform.isMacOS) {
      final (isSelected, showCheckBadge) = context.select<Selection<T>, (bool, bool)>(
        (s) => (s.isSelecting && s.isSelected({item}), s.selectedItemCount >= 2),
      );
      if (!isSelected) return const SizedBox.shrink();

      final accent = MacosPalette.of(context).accent;
      return IgnorePointer(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.0, end: 1.0),
          duration: const Duration(milliseconds: 130),
          curve: Curves.easeOutCubic,
          builder: (context, value, child) => Opacity(opacity: value, child: child),
          child: Container(
            alignment: Alignment.topRight,
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              border: Border.all(color: accent, width: 3),
              borderRadius: borderRadius,
            ),
            child: showCheckBadge
                ? TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0.72, end: 1.0),
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOutBack,
                    builder: (_, s, badge) => Transform.scale(scale: s, child: badge),
                    child: Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: accent,
                        border: Border.all(color: Colors.white, width: 1.5),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.28),
                            blurRadius: 4,
                          ),
                        ],
                      ),
                      child: const Icon(Icons.check_rounded, size: 13, color: Colors.white),
                    ),
                  )
                : null,
          ),
        ),
      );
    }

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
                    child: OverlayIcon(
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
          color: Colors.transparent,
          borderRadius: borderRadius,
        );
      case 1:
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
