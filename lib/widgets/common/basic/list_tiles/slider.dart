import 'package:aves/theme/text.dart';
import 'package:aves/widgets/desktop/macos_ui.dart';
import 'package:aves/widgets/settings/common/macos_settings_widgets.dart';
import 'package:aves/widgets/common/basic/list_tiles/common.dart';
import 'package:material_ui/material_ui.dart';

class const SliderListTile({
  super.key,
  required final TitleBuilder title,
  required final double value,
  required final ValueChanged<double>? onChanged,
  final double min = 0.0,
  final double max = 1.0,
  final int? divisions,
  final EdgeInsetsGeometry titlePadding = const EdgeInsetsDirectional.only(start: 16),
  final Widget Function(BuildContext context, double value)? titleTrailing,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    if (isMacosDesktopSettings(context)) {
      final palette = MacosPalette.of(context);
      return MacosSettingsCard(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title(context) ?? AText.valueNotAvailable,
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w500, color: palette.primaryText),
                  ),
                ),
                if (titleTrailing != null) titleTrailing!(context, value),
              ],
            ),
            const SizedBox(height: 6),
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 4,
                activeTrackColor: palette.accent,
                inactiveTrackColor: palette.controlFill,
                thumbColor: Colors.white,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8, elevation: 2),
                overlayColor: palette.accent.withValues(alpha: 0.14),
              ),
              child: Slider(
                value: value,
                onChanged: onChanged,
                min: min,
                max: max,
                divisions: divisions,
              ),
            ),
          ],
        ),
      );
    }
    final theme = Theme.of(context);
    final listTileTitleTextStyle = ListTileTheme.of(context).titleTextStyle ?? theme.textTheme.bodyLarge!.copyWith(color: theme.colorScheme.onSurface);
    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        overlayShape: const RoundSliderOverlayShape(
          // align `Slider`s on `Switch`es by matching their overlay/reaction radius
          // `kRadialReactionRadius` is used when `SwitchThemeData.splashRadius` is undefined
          overlayRadius: kRadialReactionRadius,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8),
        child: Column(
          crossAxisAlignment: .start,
          children: [
            Padding(
              padding: titlePadding,
              child: Row(
                children: [
                  Text(
                    title(context) ?? AText.valueNotAvailable,
                    style: listTileTitleTextStyle,
                  ),
                  const Spacer(),
                  if (titleTrailing != null) titleTrailing!(context, value),
                ],
              ),
            ),
            Padding(
              // match `SwitchListTile.contentPadding`
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Slider(
                value: value,
                onChanged: onChanged,
                min: min,
                max: max,
                divisions: divisions,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
