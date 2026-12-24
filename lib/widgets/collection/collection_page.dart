import 'dart:async';
import 'dart:io';

import 'package:aves/app_mode.dart';
import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/filters/filters.dart';
import 'package:aves/model/filters/query.dart';
import 'package:aves/model/filters/trash.dart';
import 'package:aves/model/highlight.dart';
import 'package:aves/model/selection.dart';
import 'package:aves/model/settings/settings.dart';
import 'package:aves/model/source/collection_lens.dart';
import 'package:aves/model/source/collection_source.dart';
import 'package:aves/services/common/services.dart';
import 'package:aves/services/macos/macos_folder_manager.dart';
import 'package:aves/theme/durations.dart';
import 'package:aves/view/view.dart';
import 'package:aves/widgets/collection/collection_grid.dart';
import 'package:aves/widgets/collection/entry_set_action_delegate.dart';
import 'package:aves/widgets/collection/selection_bar.dart';
import 'package:aves/widgets/desktop/desktop_inspector.dart';
import 'package:aves/widgets/desktop/desktop_sidebar.dart';
import 'package:aves/widgets/desktop/desktop_top_bar.dart';
import 'package:aves/widgets/desktop/macos_drag_controller.dart';
import 'package:aves/widgets/desktop/macos_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:aves/widgets/common/bars/bottom_bar/bottom_bar.dart';
import 'package:aves/widgets/common/bars/bottom_bar/common.dart';
import 'package:aves/widgets/common/basic/draggable_scrollbar/notifications.dart';
import 'package:aves/widgets/common/basic/insets.dart';
import 'package:aves/widgets/common/basic/scaffold.dart';
import 'package:aves/widgets/common/behaviour/pop/double_back.dart';
import 'package:aves/widgets/common/behaviour/pop/scope.dart';
import 'package:aves/widgets/common/behaviour/pop/tv_navigation.dart';
import 'package:aves/widgets/common/behaviour/routes.dart';
import 'package:aves/widgets/common/extensions/build_context.dart';
import 'package:aves/widgets/common/identity/aves_fab.dart';
import 'package:aves/widgets/common/providers/query_provider.dart';
import 'package:aves/widgets/common/providers/selection_provider.dart';
import 'package:aves/widgets/navigation/drawer/app_drawer.dart';
import 'package:aves/widgets/navigation/nav_bar.dart';
import 'package:aves/widgets/navigation/nav_item_state.dart';
import 'package:aves/widgets/navigation/tv_rail.dart';
import 'package:aves/widgets/viewer/entry_viewer_page.dart';
import 'package:aves_model/aves_model.dart';
import 'package:collection/collection.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class const CollectionRouteSettings({final Set<CollectionFilter>? filters}) extends RouteSettings {
  this : super(name: CollectionPage.routeName);
}

class const CollectionPage({
  super.key,
  required final CollectionSource source,
  required final Set<CollectionFilter?>? filters,
  final EntryPredicate? highlightTest,
}) extends StatefulWidget {
  static const routeName = '/collection';

  @override
  State<CollectionPage> createState() => _CollectionPageState();

  static MaterialPageRoute<dynamic> buildMaterialPageRoute({
    required CollectionSource source,
    required Set<CollectionFilter?>? filters,
    EntryPredicate? highlightTest,
  }) {
    final routeFilters = filters?.nonNulls.toSet();
    return MaterialPageRoute(
      settings: CollectionRouteSettings(filters: routeFilters),
      builder: (context) => CollectionPage(
        source: source,
        filters: routeFilters,
        highlightTest: highlightTest,
      ),
    );
  }

  static void goToTopLevel({
    required BuildContext context,
    required CollectionSource source,
    required Set<CollectionFilter?>? filters,
    EntryPredicate? highlightTest,
  }) {
    Navigator.maybeOf(context)?.pushAndRemoveUntil(
      buildMaterialPageRoute(
        source: source,
        filters: filters,
        highlightTest: highlightTest,
      ),
      (route) => false,
    );
  }
}

class _CollectionPageState extends State<CollectionPage> {
  final Set<StreamSubscription> _subscriptions = {};
  late CollectionLens _collection;
  final StreamController<DraggableScrollbarEvent> _draggableScrollBarEventStreamController = StreamController.broadcast();
  int _desktopFocusIndex = -1;
  static const String _sidebarWidthPrefKey = 'aves_macos_sidebar_width';
  static const String _sidebarCollapsedPrefKey = 'aves_macos_sidebar_collapsed_v1';
  static const double _defaultSidebarWidth = 280.0;
  static const double _minSidebarWidth = 230.0;
  static const double _maxSidebarWidth = 420.0;
  static double _cachedSidebarWidth = _defaultSidebarWidth;
  double _sidebarWidth = _cachedSidebarWidth;
  double _restoreSidebarWidth = _cachedSidebarWidth;
  static bool _cachedSidebarCollapsed = false;
  bool _sidebarCollapsed = _cachedSidebarCollapsed;
  bool _isResizingSidebar = false;
  static bool _cachedShowInspector = false;
  bool _showInspector = _cachedShowInspector;

  @override
  void initState() {
    super.initState();
    // do not seed this widget with the collection, but control its lifecycle here instead,
    // as the collection properties may change and they should not be reset by a widget update (e.g. with theme change)
    _collection = CollectionLens(
      source: widget.source,
      filters: widget.filters,
    );
    _subscriptions.add(
      settings.updateStream.where((event) => event.key == SettingKeys.enableBinKey).listen((_) {
        if (!settings.enableBin) {
          _collection.removeFilter(TrashFilter.instance);
        }
      }),
    );
    if (Platform.isMacOS) {
      MacosFolderManager.instance.addListener(_onMacosFoldersChanged);
      MacosFolderManager.instance.init();
      HardwareKeyboard.instance.addHandler(_onGridHardwareKeyEvent);
      _loadSidebarWidth();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<PageRoutingInfo>().setCurrentCollection(_collection);
      _checkInitHighlight();
    });
  }

  Future<void> _loadSidebarWidth() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getDouble(_sidebarWidthPrefKey);
      final savedCollapsed = prefs.getBool(_sidebarCollapsedPrefKey);
      if (!mounted) return;
      setState(() {
        if (saved != null && saved >= 200.0) {
          final clamped = saved.clamp(_minSidebarWidth, _maxSidebarWidth);
          _cachedSidebarWidth = clamped;
          _sidebarWidth = clamped;
          _restoreSidebarWidth = clamped;
        }
        if (savedCollapsed != null) {
          _cachedSidebarCollapsed = savedCollapsed;
          _sidebarCollapsed = savedCollapsed;
        }
      });
      if (_sidebarCollapsed) {
        MacosDesktopDragController.instance.sidebarRightEdge = 0;
      }
    } catch (_) {}
  }

  Future<void> _saveSidebarWidth() async {
    _cachedSidebarWidth = _sidebarWidth;
    _restoreSidebarWidth = _sidebarWidth;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_sidebarWidthPrefKey, _sidebarWidth);
    } catch (_) {}
  }

  Future<void> _saveSidebarCollapsed() async {
    _cachedSidebarCollapsed = _sidebarCollapsed;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_sidebarCollapsedPrefKey, _sidebarCollapsed);
    } catch (_) {}
  }

  void _toggleSidebar() {
    setState(() {
      if (_sidebarCollapsed) {
        _sidebarCollapsed = false;
        _sidebarWidth = _restoreSidebarWidth.clamp(_minSidebarWidth, _maxSidebarWidth);
      } else {
        _restoreSidebarWidth = _sidebarWidth.clamp(_minSidebarWidth, _maxSidebarWidth);
        _sidebarCollapsed = true;
        MacosDesktopDragController.instance.sidebarRightEdge = 0;
      }
    });
    _saveSidebarCollapsed();
  }

  void _onMacosFoldersChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    if (Platform.isMacOS) {
      MacosFolderManager.instance.removeListener(_onMacosFoldersChanged);
      HardwareKeyboard.instance.removeHandler(_onGridHardwareKeyEvent);
    }
    _subscriptions
      ..forEach((sub) => sub.cancel())
      ..clear();
    _collection.dispose();
    super.dispose();
  }

  bool _isTypingInTextField() {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return false;
    return focusContext.widget is EditableText || focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool _onGridHardwareKeyEvent(KeyEvent event) {
    if (!mounted) return false;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return false;
    if (ModalRoute.of(context)?.isCurrent != true) return false;
    if (_isTypingInTextField()) return false;

    final key = event.logicalKey;
    final meta = HardwareKeyboard.instance.isMetaPressed;

    if (meta && key == LogicalKeyboardKey.keyI) {
      setState(() {
        _showInspector = !_showInspector;
        _cachedShowInspector = _showInspector;
      });
      return true;
    }
    if (meta && key == LogicalKeyboardKey.keyA) {
      try {
        final selection = context.read<Selection<AvesEntry>>();
        selection.select();
        selection.addToSelection(_collection.sortedEntries);
        return true;
      } catch (_) {}
    }
    if (meta && key == LogicalKeyboardKey.keyO) {
      () async {
        if (await MacosFolderManager.instance.chooseSingleFolder()) {
          await _reloadForMacosFolders();
        }
      }();
      return true;
    }
    if (meta && key == LogicalKeyboardKey.keyR) {
      widget.source.init(scope: CollectionSource.fullScope);
      return true;
    }
    if (meta && (key == LogicalKeyboardKey.equal || key == LogicalKeyboardKey.numpadAdd)) {
      _adjustDesktopTileExtent(24);
      return true;
    }
    if (meta && (key == LogicalKeyboardKey.minus || key == LogicalKeyboardKey.numpadSubtract)) {
      _adjustDesktopTileExtent(-24);
      return true;
    }
    if (meta) return false;

    if (key == LogicalKeyboardKey.arrowRight) {
      _stepDesktopSelection(context, 1);
      return true;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      _stepDesktopSelection(context, -1);
      return true;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _stepDesktopSelection(context, 5);
      return true;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _stepDesktopSelection(context, -5);
      return true;
    }
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.space) {
      _openDesktopSelection(context);
      return true;
    }
    if (key == LogicalKeyboardKey.escape) {
      try {
        final selection = context.read<Selection<AvesEntry>>();
        if (selection.isSelecting) {
          selection.browse();
          return true;
        }
      } catch (_) {}
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return SelectionProvider<AvesEntry>(
      toSelectableItems: (entry) => entry.toSelectableItems(),
      child: ChangeNotifierProvider<CollectionLens>.value(
        // this provider should be above `TvRail`
        value: _collection,
        child: Builder(
          builder: (context) {
            if (settings.useTvLayout) return _buildTelevisionPage(context);
            if (_isDesktopWide(context)) return _buildDesktopPage(context);
            return _buildMobilePage(context);
          },
        ),
      ),
    );
  }

  bool _isDesktopWide(BuildContext context) {
    return Platform.isMacOS;
  }

  Future<void> _reloadForMacosFolders() async {
    await localMediaDb.clearEntries();
    widget.source.clearEntries();
    await widget.source.init(scope: CollectionSource.fullScope);
    if (mounted) setState(() {});
  }

  Widget _buildDesktopPage(BuildContext context) {
    final canNavigate = context.select<ValueNotifier<AppMode>, bool>((v) => v.value.canNavigate);
    final hasFolders = MacosFolderManager.instance.hasFolders;

    final page = NotificationListener<DraggableScrollbarNotification>(
      onNotification: (notification) {
        _draggableScrollBarEventStreamController.add(notification.event);
        return false;
      },
      child: AvesScaffold(
        body: Stack(
          children: [
            Row(
              children: [
                if (canNavigate) ...[
                  AnimatedContainer(
                    duration: _isResizingSidebar ? Duration.zero : const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    width: _sidebarCollapsed ? 0 : _sidebarWidth,
                    child: ClipRect(
                      child: OverflowBox(
                        alignment: Alignment.topLeft,
                        minWidth: _sidebarWidth,
                        maxWidth: _sidebarWidth,
                        child: DesktopSidebar(
                          width: _sidebarWidth,
                          collapsed: _sidebarCollapsed,
                          collection: _collection,
                          onFoldersChanged: _reloadForMacosFolders,
                        ),
                      ),
                    ),
                  ),
                  AnimatedContainer(
                    duration: _isResizingSidebar ? Duration.zero : const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    width: _sidebarCollapsed ? 0 : 1,
                    color: MacosPalette.of(context).divider,
                  ),
                ],
                Expanded(
                  child: Column(
                    children: [
                      DesktopTopBar(
                        collection: _collection,
                        onFoldersChanged: _reloadForMacosFolders,
                        onRefresh: () => widget.source.init(scope: CollectionSource.fullScope),
                        showInspector: _showInspector,
                        sidebarCollapsed: canNavigate ? _sidebarCollapsed : false,
                        onToggleInspector: () {
                          setState(() {
                            _showInspector = !_showInspector;
                            _cachedShowInspector = _showInspector;
                          });
                        },
                      ),
                      Expanded(
                        child: hasFolders ? _buildBody(context) : _buildChooseFolderPrompt(context),
                      ),
                    ],
                  ),
                ),
                if (_showInspector) ...[
                  Container(width: 1, color: MacosPalette.of(context).divider),
                  Builder(
                    builder: (context) {
                      final selection = context.watch<Selection<AvesEntry>>();
                      final entries = _collection.sortedEntries;
                      AvesEntry? inspectorEntry;
                      if (selection.isSelecting && selection.selectedItems.isNotEmpty) {
                        inspectorEntry = selection.selectedItems.first;
                      } else if (_desktopFocusIndex >= 0 && _desktopFocusIndex < entries.length) {
                        inspectorEntry = entries[_desktopFocusIndex];
                      } else if (entries.isNotEmpty) {
                        inspectorEntry = entries.first;
                      }
                      return DesktopInspectorPanel(
                        entry: inspectorEntry,
                        collection: _collection,
                        onClose: () {
                          setState(() {
                            _showInspector = false;
                            _cachedShowInspector = false;
                          });
                        },
                      );
                    },
                  ),
                ],
              ],
            ),
            if (canNavigate && !_sidebarCollapsed) ...[
              Positioned(
                left: (_sidebarWidth - 4).clamp(0.0, double.infinity),
                top: 0,
                bottom: 0,
                width: 9,
                child: MacosSplitResizer(
                  onDragStart: () => setState(() => _isResizingSidebar = true),
                  onDragDelta: (dx) {
                    final next = _sidebarWidth + dx;
                    if (next <= 96.0) {
                      setState(() {
                        _restoreSidebarWidth = _sidebarWidth.clamp(_minSidebarWidth, _maxSidebarWidth);
                        _sidebarCollapsed = true;
                        _isResizingSidebar = false;
                        MacosDesktopDragController.instance.sidebarRightEdge = 0;
                      });
                      _saveSidebarCollapsed();
                    } else {
                      setState(() {
                        _sidebarWidth = next.clamp(96.0, _maxSidebarWidth);
                      });
                    }
                  },
                  onDragEnd: () {
                    if (_isResizingSidebar || !_sidebarCollapsed) {
                      setState(() {
                        _isResizingSidebar = false;
                        if (!_sidebarCollapsed) {
                          _sidebarWidth = _sidebarWidth.clamp(_minSidebarWidth, _maxSidebarWidth);
                        }
                      });
                      if (!_sidebarCollapsed) _saveSidebarWidth();
                    }
                  },
                  onReset: () {
                    setState(() => _sidebarWidth = _defaultSidebarWidth);
                    _saveSidebarWidth();
                  },
                ),
              ),
            ],
            if (canNavigate)
              Positioned(
                left: 78,
                top: 10,
                child: MacosSidebarToggleButton(
                  collapsed: _sidebarCollapsed,
                  onPressed: _toggleSidebar,
                ),
              ),
          ],
        ),
        bottomNavigationBar: BottomBarCommon.showBottomSelectionBar<AvesEntry>(context)
            ? AppBottomBar.pinned(
                content: CollectionSelectionBarContent(
                  collection: _collection,
                ),
              )
            : AppBottomBar.empty,
        resizeToAvoidBottomInset: false,
        extendBody: true,
      ),
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _stepDesktopSelection(context, 1),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _stepDesktopSelection(context, -1),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => _stepDesktopSelection(context, 5),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => _stepDesktopSelection(context, -5),
        const SingleActivator(LogicalKeyboardKey.enter): () => _openDesktopSelection(context),
        const SingleActivator(LogicalKeyboardKey.space): () => _openDesktopSelection(context),
        const SingleActivator(LogicalKeyboardKey.escape): () {
          final selection = context.read<Selection<AvesEntry>>();
          if (selection.isSelecting) selection.browse();
        },
        const SingleActivator(LogicalKeyboardKey.keyO, meta: true): () async {
          if (await MacosFolderManager.instance.chooseSingleFolder()) {
            await _reloadForMacosFolders();
          }
        },
        const SingleActivator(LogicalKeyboardKey.keyR, meta: true): () => widget.source.init(scope: CollectionSource.fullScope),
        const SingleActivator(LogicalKeyboardKey.equal, meta: true): () => _adjustDesktopTileExtent(24),
        const SingleActivator(LogicalKeyboardKey.minus, meta: true): () => _adjustDesktopTileExtent(-24),
      },
      child: Focus(
        autofocus: true,
        child: page,
      ),
    );
  }

  Widget _buildChooseFolderPrompt(BuildContext context) {
    final palette = MacosPalette.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Container(
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: palette.cardBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: palette.divider),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  color: palette.selectedBg,
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.folder_open_rounded, size: 28, color: palette.accent),
              ),
              const SizedBox(height: 16),
              Text(
                '选择要管理的图片文件夹',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: palette.primaryText),
              ),
              const SizedBox(height: 8),
              Text(
                'Aves 只会扫描并显示你指定的文件夹里的图片，\n不会混入桌面或下载目录里的其他无关文件。',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: palette.secondaryText, height: 1.5),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: () async {
                  if (await MacosFolderManager.instance.chooseSingleFolder()) {
                    await _reloadForMacosFolders();
                  }
                },
                icon: const Icon(Icons.folder_open_rounded, size: 16),
                label: const Text('选择图片文件夹 (⌘O)', style: TextStyle(fontSize: 13)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _stepDesktopSelection(BuildContext context, int delta) {
    final entries = _collection.sortedEntries;
    if (entries.isEmpty) return;
    if (_desktopFocusIndex < 0 || _desktopFocusIndex >= entries.length) {
      _desktopFocusIndex = delta >= 0 ? 0 : entries.length - 1;
    } else {
      _desktopFocusIndex = (_desktopFocusIndex + delta).clamp(0, entries.length - 1);
    }
    final target = entries[_desktopFocusIndex];
    context.read<HighlightInfo>().trackItem(target, animate: true, highlightItem: target);
  }

  void _openDesktopSelection(BuildContext context) {
    final entries = _collection.sortedEntries;
    if (entries.isEmpty) return;
    final idx = (_desktopFocusIndex >= 0 && _desktopFocusIndex < entries.length) ? _desktopFocusIndex : 0;
    final entry = entries[idx];
    final viewerCollection = _collection.copyWith(listenToSource: false);
    Navigator.maybeOf(context)?.push(
      TransparentMaterialPageRoute(
        settings: const RouteSettings(name: EntryViewerPage.routeName),
        transitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (context, _, _) => EntryViewerPage(
          collection: viewerCollection,
          initialEntry: entry,
        ),
      ),
    );
  }

  void _adjustDesktopTileExtent(double delta) {
    final current = settings.getTileExtent(CollectionPage.routeName);
    final next = ((current == 0 ? 140.0 : current) + delta).clamp(72.0, 360.0);
    settings.setTileExtent(CollectionPage.routeName, next);
  }

  Widget _buildTelevisionPage(BuildContext context) {
    return AvesScaffold(
      body: Row(
        children: [
          TvRail(
            controller: context.read<TvRailController>(),
            collection: _collection,
          ),
          Expanded(child: _buildBody(context)),
        ],
      ),
      resizeToAvoidBottomInset: false,
      extendBody: true,
    );
  }

  Widget _buildMobilePage(BuildContext context) {
    return NotificationListener<DraggableScrollbarNotification>(
      onNotification: (notification) {
        _draggableScrollBarEventStreamController.add(notification.event);
        return false;
      },
      child: AvesScaffold(
        body: _buildBody(context),
        floatingActionButton: _buildFab(context),
        drawer: _buildDrawer(context),
        bottomNavigationBar: _buildBottomBar(context),
        resizeToAvoidBottomInset: false,
        extendBody: true,
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final liveFilter = _collection.filters.firstWhereOrNull((v) => v is QueryFilter && v.live) as QueryFilter?;

    final body = QueryProvider(
      startEnabled: settings.getShowTitleQuery(context.currentRouteName!),
      initialQuery: liveFilter?.query,
      child: Builder(
        builder: (context) {
          return AvesPopScope(
            handlers: [
              APopHandler(
                canPop: (context) => context.select<Selection<AvesEntry>, bool>((v) => !v.isSelecting),
                onPopBlocked: (context) => context.read<Selection<AvesEntry>>().browse(),
              ),
              tvNavigationPopHandler,
              doubleBackPopHandler,
            ],
            child: GestureAreaProtectorStack(
              child: DirectionalSafeArea(
                start: !settings.useTvLayout,
                top: false,
                bottom: false,
                child: const CollectionGrid(
                  // key is expected by test driver
                  key: Key('collection-grid'),
                  settingsRouteKey: CollectionPage.routeName,
                ),
              ),
            ),
          );
        },
      ),
    );
    return body;
  }

  Widget? _buildDrawer(BuildContext context) {
    final canNavigate = context.select<ValueNotifier<AppMode>, bool>((v) => v.value.canNavigate);
    return canNavigate ? AppDrawer(currentCollection: _collection) : null;
  }

  Widget? _buildFab(BuildContext context) {
    final (isSelecting, selectedItemCount) = context.select<Selection<AvesEntry>, (bool, int)>((v) => (v.isSelecting, v.selectedItemCount));

    final actionDelegate = EntrySetActionDelegate();
    final action = EntrySetActions.fab.firstWhereOrNull((action) {
      return actionDelegate.isVisible(
        action,
        appMode: context.watch<ValueNotifier<AppMode>>().value,
        isSelecting: isSelecting,
        isTrash: _collection.filters.contains(TrashFilter.instance),
      );
    });

    if (action != null) {
      final canApply = actionDelegate.canApply(
        action,
        isSelecting: isSelecting,
        collection: _collection,
        selectableItemCount: _collection.selectableEntryCount,
        selectedItemCount: selectedItemCount,
      );

      return AvesFab(
        tooltip: action.getText(context),
        icon: action.getIcon(),
        onPressed: canApply ? () => actionDelegate.onActionSelected(context, action) : null,
      );
    }

    return null;
  }

  Widget _buildBottomBar(BuildContext context) {
    if (BottomBarCommon.showBottomSelectionBar<AvesEntry>(context)) {
      return AppBottomBar.pinned(
        content: CollectionSelectionBarContent(
          collection: _collection,
        ),
      );
    }

    if (BottomBarCommon.showBottomNavigationBar(context)) {
      return AppBottomBar.floating(
        scrollEvents: _draggableScrollBarEventStreamController.stream,
        content: NavBarContent(
          collection: _collection,
        ),
      );
    }

    return AppBottomBar.empty;
  }

  Future<void> _checkInitHighlight() async {
    final highlightTest = widget.highlightTest;
    if (highlightTest == null) return;

    final item = _collection.sortedEntries.firstWhereOrNull(highlightTest);
    if (item == null) return;

    final delayDuration = context.read<DurationsData>().staggeredAnimationPageTarget;
    await Future.pause(delayDuration + ADurations.highlightScrollInitDelay);

    if (!mounted) return;
    final animate = context.read<Settings>().animate;
    context.read<HighlightInfo>().trackItem(item, animate: animate, highlightItem: item);
  }
}
