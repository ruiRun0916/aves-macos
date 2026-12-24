import 'package:aves/model/settings/settings.dart';
import 'package:aves/theme/text.dart';
import 'package:aves/widgets/common/basic/scaffold.dart';
import 'package:aves/widgets/desktop/macos_ui.dart';
import 'package:aves/widgets/settings/common/tiles/sub_page.dart';
import 'package:aves/widgets/common/basic/list_tiles/common.dart';
import 'package:aves/widgets/dialogs/selection_dialogs/common.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Whether settings widgets are being rendered inside the macOS desktop settings window.
bool isMacosDesktopSettings(BuildContext context) =>
    DesktopSettingsNavScope.maybeOf(context) != null;

/// A standalone rounded card containing a settings row, modeled after macOS System Settings.
class MacosSettingsCard extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final bool enabled;

  const MacosSettingsCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
    this.enabled = true,
  });

  @override
  State<MacosSettingsCard> createState() => _MacosSettingsCardState();
}

class _MacosSettingsCardState extends State<MacosSettingsCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    final bg = widget.enabled
        ? (palette.isDark ? const Color(0xFF2B2B30) : Colors.white)
        : (palette.isDark ? const Color(0xFF252529) : const Color(0xFFF7F7F9));
    final hoverBg = palette.isDark ? const Color(0xFF35353B) : const Color(0xFFF5F5F9);

    Widget content = AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOutCubic,
      constraints: const BoxConstraints(minHeight: 60),
      padding: widget.padding,
      decoration: BoxDecoration(
        color: _hovered && widget.onTap != null && widget.enabled ? hoverBg : bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: palette.isDark ? const Color(0x24FFFFFF) : const Color(0x16000000),
          width: 0.9,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: palette.isDark ? 0.16 : 0.04),
            blurRadius: 6,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Opacity(opacity: widget.enabled ? 1 : 0.45, child: widget.child),
    );

    if (widget.onTap != null && widget.enabled) {
      content = MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: content,
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: content,
    );
  }
}

class MacosSettingsRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool enabled;

  const MacosSettingsRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    return MacosSettingsCard(
      onTap: onTap,
      enabled: enabled,
      child: Row(
        children: [
          if (leading != null) ...[
            SizedBox(width: 34, height: 34, child: Center(child: leading)),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w500,
                    color: palette.primaryText,
                    height: 1.25,
                  ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    subtitle!,
                    style: TextStyle(
                      fontSize: 13,
                      color: palette.secondaryText,
                      height: 1.3,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 12),
            trailing!,
          ],
        ],
      ),
    );
  }
}

class MacosSettingsValueTrailing extends StatelessWidget {
  final String value;
  final Widget? extra;

  const MacosSettingsValueTrailing({super.key, required this.value, this.extra});

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (extra != null) ...[extra!, const SizedBox(width: 8)],
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 220),
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right,
            style: TextStyle(fontSize: 14, color: palette.secondaryText),
          ),
        ),
        const SizedBox(width: 4),
        Icon(Icons.chevron_right_rounded, size: 20, color: palette.secondaryText.withValues(alpha: 0.8)),
      ],
    );
  }
}

/// Native macOS green toggle switch.
class MacosToggle extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;

  const MacosToggle({super.key, required this.value, this.onChanged});

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    final enabled = onChanged != null;
    final trackColor = value
        ? const Color(0xFF34C759)
        : (palette.isDark ? const Color(0xFF4A4A4E) : const Color(0xFFD1D1D6));

    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? () => onChanged!(!value) : null,
        child: Opacity(
          opacity: enabled ? 1 : 0.45,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            width: 40,
            height: 23,
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: trackColor,
              borderRadius: BorderRadius.circular(12),
            ),
            child: AnimatedAlign(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              alignment: value ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                width: 19,
                height: 19,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.20),
                      blurRadius: 2.5,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class MacosSettingsSwitchRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const MacosSettingsSwitchRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    required this.value,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    return MacosSettingsRow(
      title: title,
      subtitle: subtitle,
      leading: leading,
      enabled: enabled,
      onTap: enabled ? () => onChanged!(!value) : null,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (trailing != null) ...[
            AnimatedOpacity(
              duration: const Duration(milliseconds: 160),
              opacity: value && enabled ? 1 : 0.35,
              child: trailing!,
            ),
            const SizedBox(width: 12),
          ],
          MacosToggle(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

/// Selection row backed by a native frosted macOS popup menu.
class MacosSettingsSelectionRow<T> extends StatefulWidget {
  final List<T> values;
  final String Function(BuildContext, T) getName;
  final T Function(BuildContext, Settings) selector;
  final ValueChanged<T> onSelection;
  final TitleBuilder title;
  final WidgetBuilder? trailingBuilder;
  final String? dialogTitle;
  final TextBuilder<T>? optionSubtitleBuilder;

  const MacosSettingsSelectionRow({
    super.key,
    required this.values,
    required this.getName,
    required this.selector,
    required this.onSelection,
    required this.title,
    this.trailingBuilder,
    this.dialogTitle,
    this.optionSubtitleBuilder,
  });

  @override
  State<MacosSettingsSelectionRow<T>> createState() => _MacosSettingsSelectionRowState<T>();
}

class _MacosSettingsSelectionRowState<T> extends State<MacosSettingsSelectionRow<T>> {
  final GlobalKey _key = GlobalKey();

  Future<void> _openMenu(BuildContext context, T current) async {
    final box = _key.currentContext?.findRenderObject() as RenderBox?;
    final pos = box != null
        ? box.localToGlobal(Offset(box.size.width - 270, box.size.height + 4))
        : const Offset(400, 300);
    final chosen = await showMacosContextMenu<T>(
      context: context,
      position: pos,
      minWidth: 250,
      items: [
        if (widget.dialogTitle != null) MacosMenuHeader<T>(widget.dialogTitle!),
        ...widget.values.map((v) {
          final subtitle = widget.optionSubtitleBuilder?.call(v);
          return MacosMenuItem<T>(
            value: v,
            label: widget.getName(context, v),
            subtitle: subtitle,
            checked: v == current,
          );
        }),
      ],
    );
    if (chosen != null) widget.onSelection(chosen);
  }

  @override
  Widget build(BuildContext context) {
    return Selector<Settings, T>(
      selector: widget.selector,
      builder: (context, current, child) {
        return KeyedSubtree(
          key: _key,
          child: MacosSettingsRow(
            title: widget.title(context) ?? AText.valueNotAvailable,
            trailing: MacosSettingsValueTrailing(
              value: widget.getName(context, current),
              extra: widget.trailingBuilder?.call(context),
            ),
            onTap: () => _openMenu(context, current),
          ),
        );
      },
    );
  }
}

class MacosSettingsMultiSelectionRow<T> extends StatelessWidget {
  final List<T> values;
  final String Function(BuildContext, T) getName;
  final Set<T> Function(BuildContext, Settings) selector;
  final ValueChanged<Set<T>> onSelection;
  final TitleBuilder title;
  final String? noneSubtitle;
  final String? dialogTitle;
  final IconBuilder<T>? optionLeadingBuilder;
  final TextBuilder<T>? optionSubtitleBuilder;

  const MacosSettingsMultiSelectionRow({
    super.key,
    required this.values,
    required this.getName,
    required this.selector,
    required this.onSelection,
    required this.title,
    this.noneSubtitle,
    this.dialogTitle,
    this.optionLeadingBuilder,
    this.optionSubtitleBuilder,
  });

  @override
  Widget build(BuildContext context) {
    return Selector<Settings, Set<T>>(
      selector: selector,
      builder: (context, current, child) {
        final subtitle = current.isEmpty
            ? noneSubtitle
            : current.map((v) => getName(context, v)).join(AText.separator);
        return MacosSettingsRow(
          title: title(context) ?? AText.valueNotAvailable,
          subtitle: subtitle,
          trailing: Icon(Icons.chevron_right_rounded, size: 20, color: MacosPalette.of(context).secondaryText),
          onTap: () async {
            final result = await showMacosSettingsMultiPicker<T>(
              context: context,
              title: dialogTitle ?? title(context) ?? '',
              values: values,
              initial: current.toSet(),
              getName: getName,
              optionLeadingBuilder: optionLeadingBuilder,
              optionSubtitleBuilder: optionSubtitleBuilder,
            );
            if (result != null) onSelection(result);
          },
        );
      },
    );
  }
}

Future<Set<T>?> showMacosSettingsMultiPicker<T>({
  required BuildContext context,
  required String title,
  required List<T> values,
  required Set<T> initial,
  required String Function(BuildContext, T) getName,
  IconBuilder<T>? optionLeadingBuilder,
  TextBuilder<T>? optionSubtitleBuilder,
}) {
  final selected = initial.toSet();
  return showDialog<Set<T>>(
    context: context,
    barrierColor: Colors.black26,
    builder: (ctx) {
      final palette = MacosPalette.of(ctx);
      return StatefulBuilder(
        builder: (ctx, setDialogState) {
          return Dialog(
            backgroundColor: Colors.transparent,
            elevation: 0,
            child: Container(
              width: 440,
              constraints: const BoxConstraints(maxHeight: 560),
              decoration: BoxDecoration(
                color: palette.isDark ? const Color(0xFF2C2C30) : const Color(0xFFF6F6F8),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: palette.divider),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: palette.isDark ? 0.5 : 0.22),
                    blurRadius: 32,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(22, 20, 22, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: palette.primaryText),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      children: values.map((v) {
                        final isOn = selected.contains(v);
                        final sub = optionSubtitleBuilder?.call(v);
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => setDialogState(() {
                              if (isOn) {
                                selected.remove(v);
                              } else {
                                selected.add(v);
                              }
                            }),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                              child: Row(
                                children: [
                                  Container(
                                    width: 22,
                                    height: 22,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: isOn ? palette.accent : Colors.transparent,
                                      border: Border.all(
                                        color: isOn ? palette.accent : palette.secondaryText.withValues(alpha: 0.6),
                                        width: 1.5,
                                      ),
                                    ),
                                    child: isOn ? const Icon(Icons.check_rounded, size: 15, color: Colors.white) : null,
                                  ),
                                  if (optionLeadingBuilder != null) ...[
                                    const SizedBox(width: 10),
                                    Icon(optionLeadingBuilder(v), size: 19, color: palette.secondaryText),
                                  ],
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(getName(ctx, v), style: TextStyle(fontSize: 14.5, color: palette.primaryText)),
                                        if (sub != null && sub.isNotEmpty)
                                          Text(sub, style: TextStyle(fontSize: 12.5, color: palette.secondaryText)),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.of(ctx).pop(null),
                          child: const Text('取消'),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: palette.accent,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          onPressed: () => Navigator.of(ctx).pop(selected),
                          child: const Text('完成'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

Future<int?> showMacosSettingsDurationPicker({
  required BuildContext context,
  required int initialSeconds,
}) {
  double seconds = initialSeconds.clamp(1, 600).toDouble();
  return showDialog<int>(
    context: context,
    barrierColor: Colors.black26,
    builder: (ctx) {
      final palette = MacosPalette.of(ctx);
      return StatefulBuilder(
        builder: (ctx, setDialogState) {
          final total = seconds.round();
          final mins = total ~/ 60;
          final secs = total % 60;
          final label = [
            if (mins > 0) '$mins 分钟',
            if (secs > 0 || mins == 0) '$secs 秒',
          ].join(' ');
          return Dialog(
            backgroundColor: Colors.transparent,
            elevation: 0,
            child: Container(
              width: 400,
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: palette.isDark ? const Color(0xFF2C2C30) : const Color(0xFFF6F6F8),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: palette.divider),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.25),
                    blurRadius: 30,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('持续时间', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: palette.primaryText)),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: Slider(
                          min: 1,
                          max: 600,
                          value: seconds.clamp(1, 600),
                          onChanged: (v) => setDialogState(() => seconds = v),
                        ),
                      ),
                      SizedBox(
                        width: 92,
                        child: Text(
                          label,
                          textAlign: TextAlign.right,
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: palette.primaryText),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(onPressed: () => Navigator.of(ctx).pop(null), child: const Text('取消')),
                      const SizedBox(width: 8),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: palette.accent,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        onPressed: () => Navigator.of(ctx).pop(seconds.round()),
                        child: const Text('确定'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}


/// Renders a settings sub-page cleanly inside the desktop split view (no mobile AppBar),
/// while keeping the original mobile scaffold for non-desktop platforms.
class SettingsSubPageFrame extends StatelessWidget {
  final String title;
  final Widget body;
  final List<Widget>? actions;

  const SettingsSubPageFrame({
    super.key,
    required this.title,
    required this.body,
    this.actions,
  });

  @override
  Widget build(BuildContext context) {
    if (isMacosDesktopSettings(context)) {
      return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 836),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 8, 28, 32),
            child: body,
          ),
        ),
      );
    }
    return AvesScaffold(
      appBar: AppBar(title: Text(title), actions: actions),
      body: SafeArea(child: body),
    );
  }
}
