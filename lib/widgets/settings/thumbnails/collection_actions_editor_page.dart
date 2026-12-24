import 'package:aves/model/settings/settings.dart';
import 'package:aves/view/view.dart';
import 'package:aves/widgets/common/basic/scaffold.dart';
import 'package:aves/widgets/common/extensions/build_context.dart';
import 'package:aves/widgets/desktop/macos_ui.dart';
import 'package:aves/widgets/settings/common/macos_settings_widgets.dart';
import 'package:aves/widgets/settings/common/quick_actions/editor_page.dart';
import 'package:aves_model/aves_model.dart';
import 'package:material_ui/material_ui.dart';

class CollectionActionEditorPage extends StatefulWidget {
  static const routeName = '/settings/collection_actions';

  static const List<String> settingKeys = [
    SettingKeys.collectionBrowsingQuickActionsKey,
    SettingKeys.collectionSelectionQuickActionsKey,
  ];

  const new({super.key});

  @override
  State<CollectionActionEditorPage> createState() => _CollectionActionEditorPageState();
}

class _CollectionActionEditorPageState extends State<CollectionActionEditorPage> {
  int _tabIndex = 0;
  late final QuickActionEditorController<EntrySetAction> _browsingController;
  late final QuickActionEditorController<EntrySetAction> _selectingController;

  @override
  void initState() {
    super.initState();
    _browsingController = QuickActionEditorController(
      load: () => settings.collectionBrowsingQuickActions,
      save: (actions) => settings.collectionBrowsingQuickActions = actions,
    );
    _selectingController = QuickActionEditorController(
      load: () => settings.collectionSelectionQuickActions,
      save: (actions) => settings.collectionSelectionQuickActions = actions,
    );
  }

  @override
  void dispose() {
    _browsingController.dispose();
    _selectingController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tabs = <(Tab, Widget)>[
      (
        Tab(text: l10n.settingsCollectionQuickActionTabBrowsing),
        QuickActionEditorBody<EntrySetAction>(
          bannerText: context.l10n.settingsCollectionBrowsingQuickActionEditorBanner,
          allAvailableActions: const [
            EntrySetActions.collectionEditorBrowsing,
          ],
          actionIcon: (context, action) => action.getIcon(),
          actionText: (context, action) => action.getText(context),
          controller: _browsingController,
        ),
      ),
      (
        Tab(text: l10n.settingsCollectionQuickActionTabSelecting),
        QuickActionEditorBody<EntrySetAction>(
          bannerText: context.l10n.settingsCollectionSelectionQuickActionEditorBanner,
          allAvailableActions: const [
            EntrySetActions.collectionEditorSelectionRegular,
            EntrySetActions.collectionEditorSelectionEdit,
          ],
          actionIcon: (context, action) => action.getIcon(),
          actionText: (context, action) => action.getText(context),
          controller: _selectingController,
        ),
      ),
    ];

    if (isMacosDesktopSettings(context)) {
      return SettingsSubPageFrame(
        title: l10n.settingsCollectionQuickActionEditorPageTitle,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MacosSegmentedControl<int>(
              segments: [
                MacosSegment(value: 0, label: l10n.settingsCollectionQuickActionTabBrowsing),
                MacosSegment(value: 1, label: l10n.settingsCollectionQuickActionTabSelecting),
              ],
              selected: _tabIndex,
              onChanged: (i) => setState(() => _tabIndex = i),
            ),
            const SizedBox(height: 14),
            Expanded(
              child: IndexedStack(
                index: _tabIndex,
                children: tabs.map((t) => t.$2).toList(),
              ),
            ),
          ],
        ),
      );
    }
    return DefaultTabController(
      length: tabs.length,
      child: AvesScaffold(
        appBar: AppBar(
          title: Text(context.l10n.settingsCollectionQuickActionEditorPageTitle),
          bottom: TabBar(
            tabs: tabs.map((t) => t.$1).toList(),
          ),
        ),
        body: SafeArea(
          child: TabBarView(
            children: tabs.map((t) => t.$2).toList(),
          ),
        ),
      ),
    );
  }
}
