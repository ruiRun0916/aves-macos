import 'package:aves/model/filters/filters.dart';
import 'package:aves/model/settings/settings.dart';
import 'package:aves/theme/icons.dart';
import 'package:aves/widgets/common/basic/divider.dart';
import 'package:aves/widgets/common/basic/font_size_icon_theme.dart';
import 'package:aves/widgets/common/basic/scaffold.dart';
import 'package:aves/widgets/desktop/macos_ui.dart';
import 'package:aves/widgets/settings/common/macos_settings_widgets.dart';
import 'package:aves/widgets/common/extensions/build_context.dart';
import 'package:aves/widgets/common/identity/aves_filter_chip.dart';
import 'package:aves/widgets/common/identity/empty.dart';
import 'package:aves_model/aves_model.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class const HiddenItemsPage({super.key}) extends StatelessWidget {
  static const routeName = '/settings/hidden_items';

  static const List<String> settingKeys = [
    SettingKeys.hiddenFiltersKey,
    SettingKeys.deactivatedHiddenFiltersKey,
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (isMacosDesktopSettings(context)) {
      return Selector<Settings, Set<CollectionFilter>>(
        selector: (context, s) => settings.hiddenFilters.toSet(),
        builder: (context, activatedHiddenFilters, child) {
          return Selector<Settings, Set<CollectionFilter>>(
            selector: (context, s) => settings.deactivatedHiddenFilters.toSet(),
            builder: (context, deactivatedHiddenFilters, child) {
              final allHiddenFilters = {...activatedHiddenFilters, ...deactivatedHiddenFilters};
              final filterList = allHiddenFilters.toList()..sort();
              final palette = MacosPalette.of(context);
              return ListView(
                padding: const EdgeInsets.fromLTRB(28, 8, 28, 32),
                children: [
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 780),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          MacosSettingsCard(
                            padding: const EdgeInsets.all(18),
                            child: Row(
                              children: [
                                Icon(Icons.info_outline_rounded, size: 20, color: palette.accent),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    l10n.settingsHiddenFiltersBanner,
                                    style: TextStyle(fontSize: 14, color: palette.secondaryText, height: 1.4),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (filterList.isEmpty)
                            MacosSettingsCard(
                              child: Center(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 18),
                                  child: Text(
                                    l10n.settingsHiddenFiltersEmpty,
                                    style: TextStyle(fontSize: 15, color: palette.secondaryText),
                                  ),
                                ),
                              ),
                            )
                          else
                            ...filterList.map((filter) {
                              final active = activatedHiddenFilters.contains(filter);
                              return MacosSettingsSwitchRow(
                                title: filter.getLabel(context),
                                value: active,
                                onChanged: (v) => settings.activateHiddenFilter(filter, v),
                                trailing: IconButton(
                                  tooltip: '取消隐藏',
                                  icon: Icon(Icons.close_rounded, size: 18, color: palette.secondaryText),
                                  onPressed: () => settings.changeFilterVisibility({filter}, true),
                                ),
                              );
                            }),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      );
    }
    return AvesScaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !settings.useTvLayout,
        title: Text(l10n.settingsHiddenItemsPageTitle),
      ),
      body: SafeArea(
        child: Selector<Settings, Set<CollectionFilter>>(
          selector: (context, s) => settings.hiddenFilters.toSet(),
          builder: (context, activatedHiddenFilters, child) {
            return Selector<Settings, Set<CollectionFilter>>(
              selector: (context, s) => settings.deactivatedHiddenFilters.toSet(),
              builder: (context, deactivatedHiddenFilters, child) {
                final allHiddenFilters = {
                  ...activatedHiddenFilters,
                  ...deactivatedHiddenFilters,
                };
                if (allHiddenFilters.isEmpty) {
                  return Column(
                    crossAxisAlignment: .start,
                    children: [
                      _Banner(bannerText: context.l10n.settingsHiddenFiltersBanner),
                      const ThinDivider(),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: EmptyContent(
                            icon: AIcons.hide,
                            text: context.l10n.settingsHiddenFiltersEmpty,
                          ),
                        ),
                      ),
                    ],
                  );
                }

                final filterList = allHiddenFilters.toList()..sort();
                return ListView(
                  children: [
                    _Banner(bannerText: context.l10n.settingsHiddenFiltersBanner),
                    const ThinDivider(),
                    const SizedBox(height: 8),
                    ...filterList.map((filter) {
                      void onRemove(CollectionFilter filter) => settings.changeFilterVisibility({filter}, true);
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: LayoutBuilder(
                                builder: (context, constraints) {
                                  return Row(
                                    children: [
                                      AvesFilterChip(
                                        filter: filter,
                                        maxWidth: constraints.maxWidth,
                                        onTap: onRemove,
                                        onRemove: onRemove,
                                        onLongPress: (context, filter, tapPosition) {
                                          AvesFilterChip.showDefaultLongPressMenu(context, filter, tapPosition, canNavigate: false);
                                        },
                                      ),
                                      const Spacer(),
                                    ],
                                  );
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            Switch(
                              value: activatedHiddenFilters.contains(filter),
                              onChanged: (v) => settings.activateHiddenFilter(filter, v),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class const _Banner({required final String bannerText}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          const FontSizeIconTheme(child: Icon(AIcons.info)),
          const SizedBox(width: 16),
          Expanded(child: Text(bannerText)),
        ],
      ),
    );
  }
}
