import 'package:aves/theme/text.dart';
import 'package:aves/widgets/common/basic/list_tiles/common.dart';
import 'package:aves/widgets/desktop/macos_ui.dart';
import 'package:aves/widgets/settings/common/macos_settings_widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Allows desktop Settings to open 2nd/3rd-level sub-pages inline inside the right panel
/// instead of pushing full-screen mobile routes.
class DesktopSettingsNavScope extends InheritedWidget {
  final void Function(String title, String routeName, WidgetBuilder builder) openSubPage;
  final VoidCallback? popSubPage;

  const DesktopSettingsNavScope({
    super.key,
    required this.openSubPage,
    this.popSubPage,
    required super.child,
  });

  static DesktopSettingsNavScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<DesktopSettingsNavScope>();
  }

  @override
  bool updateShouldNotify(DesktopSettingsNavScope oldWidget) => openSubPage != oldWidget.openSubPage || popSubPage != oldWidget.popSubPage;
}

class const SettingsSubPageTile({
  super.key,
  required final TitleBuilder title,
  final WidgetBuilder? subtitle,
  required final String routeName,
  required final WidgetBuilder builder,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final desktopScope = DesktopSettingsNavScope.maybeOf(context);
    final resolvedTitle = title(context) ?? AText.valueNotAvailable;
    if (desktopScope != null) {
      return MacosSettingsRow(
        title: resolvedTitle,
        trailing: Icon(Icons.chevron_right_rounded, size: 20, color: MacosPalette.of(context).secondaryText),
        onTap: () => desktopScope.openSubPage(resolvedTitle, routeName, builder),
      );
    }
    return ListTile(
      title: Text(resolvedTitle),
      subtitle: subtitle?.call(context),
      trailing: null,
      onTap: () {
        Navigator.maybeOf(context)?.push(
          MaterialPageRoute(
            settings: RouteSettings(name: routeName),
            builder: builder,
          ),
        );
      },
    );
  }
}
