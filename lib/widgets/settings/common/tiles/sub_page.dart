import 'package:aves/theme/text.dart';
import 'package:aves/widgets/common/basic/list_tiles/common.dart';
import 'package:material_ui/material_ui.dart';

/// Allows desktop Settings to open 2nd/3rd-level sub-pages inline inside the right panel
/// instead of pushing full-screen mobile routes.
class DesktopSettingsNavScope extends InheritedWidget {
  final void Function(String title, String routeName, WidgetBuilder builder) openSubPage;

  const DesktopSettingsNavScope({
    super.key,
    required this.openSubPage,
    required super.child,
  });

  static DesktopSettingsNavScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<DesktopSettingsNavScope>();
  }

  @override
  bool updateShouldNotify(DesktopSettingsNavScope oldWidget) => openSubPage != oldWidget.openSubPage;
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
    return ListTile(
      title: Text(resolvedTitle),
      subtitle: subtitle?.call(context),
      trailing: desktopScope != null ? const Icon(Icons.chevron_right_rounded, size: 18) : null,
      onTap: () {
        if (desktopScope != null) {
          desktopScope.openSubPage(resolvedTitle, routeName, builder);
        } else {
          Navigator.maybeOf(context)?.push(
            MaterialPageRoute(
              settings: RouteSettings(name: routeName),
              builder: builder,
            ),
          );
        }
      },
    );
  }
}
