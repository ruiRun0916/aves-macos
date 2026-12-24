import 'dart:ui' as ui;

import 'package:aves/model/settings/settings.dart';
import 'package:aves/theme/durations.dart';
import 'package:aves/widgets/common/extensions/build_context.dart';
import 'package:aves/widgets/desktop/macos_ui.dart';
import 'package:aves/widgets/settings/common/macos_settings_widgets.dart';
import 'package:aves/widgets/settings/common/tiles/sub_page.dart';
import 'package:aves/widgets/settings/language/locale_selection_page.dart';
import 'package:aves/widgets/settings/language/locales.dart';
import 'package:aves_model/aves_model.dart';
import 'package:collection/collection.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class const LocaleTile({super.key}) extends StatelessWidget {
  static const systemLocaleOption = ui.Locale('system');

  static const List<String> settingKeys = [SettingKeys.localeKey];

  @override
  Widget build(BuildContext context) {
    if (isMacosDesktopSettings(context)) {
      return Selector<Settings, ui.Locale?>(
        selector: (context, s) => s.basicLocale,
        builder: (context, locale, child) {
          final currentName = locale == null ? context.l10n.settingsSystemDefault : getLocaleName(locale);
          return MacosSettingsRow(
            title: context.l10n.settingsLanguageTile,
            trailing: MacosSettingsValueTrailing(value: currentName),
            onTap: () {
              DesktopSettingsNavScope.maybeOf(context)?.openSubPage(
                context.l10n.settingsLanguageTile,
                LocaleSelectionPage.routeName,
                (_) => const DesktopLocalePickerPage(),
              );
            },
          );
        },
      );
    }

    return ListTile(
      // key is expected by test driver
      key: const Key('tile-language'),
      title: Text(context.l10n.settingsLanguageTile),
      subtitle: Selector<Settings, ui.Locale?>(
        selector: (context, s) => settings.basicLocale,
        builder: (context, locale, child) {
          return Text(locale == null ? context.l10n.settingsSystemDefault : getLocaleName(locale));
        },
      ),
      onTap: () async {
        final value = await Navigator.maybeOf(context)?.push<ui.Locale>(
          MaterialPageRoute(
            settings: const RouteSettings(name: LocaleSelectionPage.routeName),
            builder: (context) => const LocaleSelectionPage(),
          ),
        );
        // wait for the dialog to hide
        await Future.pause(ADurations.pageTransitionLoose * timeDilation);
        if (value != null) {
          settings.basicLocale = value == systemLocaleOption ? null : value;
        }
      },
    );
  }

  static String getLocaleName(ui.Locale locale) {
    final bcp47 = locale.toLanguageTag();
    return KnownLocale.all.firstWhereOrNull((v) => v.bcp47 == bcp47)?.endonym ?? bcp47;
  }
}

/// Inline desktop locale picker rendered inside the right settings pane (no mobile AppBar).
class const DesktopLocalePickerPage({super.key}) extends StatefulWidget {
  @override
  State<DesktopLocalePickerPage> createState() => _DesktopLocalePickerPageState();
}

class _DesktopLocalePickerPageState extends State<DesktopLocalePickerPage> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = MacosPalette.of(context);
    final current = settings.basicLocale;
    final q = _query.trim().toLowerCase();
    final locales = KnownLocale.all
        .where((v) => q.isEmpty || v.endonym.toLowerCase().contains(q) || v.bcp47.toLowerCase().contains(q))
        .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 8, 28, 32),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  height: 40,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: palette.isDark ? const Color(0xFF2C2C30) : Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: palette.divider),
                  ),
                  child: TextField(
                    controller: _searchController,
                    autofocus: false,
                    onChanged: (v) => setState(() => _query = v),
                    style: TextStyle(fontSize: 14.5, color: palette.primaryText),
                    decoration: InputDecoration(
                      hintText: '搜索语言',
                      hintStyle: TextStyle(fontSize: 14.5, color: palette.secondaryText),
                      prefixIcon: Icon(Icons.search_rounded, size: 18, color: palette.secondaryText),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                  ),
                ),
                if (current == null && q.isEmpty)
                  _localeRow(context, title: context.l10n.settingsSystemDefault, selected: true, onTap: () {
                    settings.basicLocale = null;
                    DesktopSettingsNavScope.maybeOf(context)?.popSubPage?.call();
                  }),
                ...locales.map((loc) {
                  final tag = loc.bcp47;
                  final selected = current != null && current.toLanguageTag() == tag;
                  return _localeRow(
                    context,
                    title: loc.endonym,
                    subtitle: tag,
                    selected: selected,
                    onTap: () {
                      settings.basicLocale = ui.Locale(tag);
                      DesktopSettingsNavScope.maybeOf(context)?.popSubPage?.call();
                    },
                  );
                }),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _localeRow(BuildContext context, {required String title, String? subtitle, required bool selected, required VoidCallback onTap}) {
    final palette = MacosPalette.of(context);
    return MacosSettingsRow(
      title: title,
      subtitle: subtitle,
      trailing: selected
          ? Icon(Icons.check_rounded, size: 20, color: palette.accent)
          : const SizedBox(width: 20),
      onTap: onTap,
    );
  }
}
