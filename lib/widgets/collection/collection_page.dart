import 'dart:async';
import 'dart:io';

import 'package:aves/app_mode.dart';
import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/favourites.dart';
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
import 'package:aves/services/macos/macos_media_fetch_service.dart';
import 'package:aves/theme/durations.dart';
import 'package:aves/view/view.dart';
import 'package:aves/widgets/collection/collection_grid.dart';
import 'package:aves/widgets/collection/entry_set_action_delegate.dart';
import 'package:aves/widgets/collection/selection_bar.dart';
import 'package:aves/widgets/common/bars/bottom_bar/bottom_bar.dart';
import 'package:aves/widgets/common/bars/bottom_bar/common.dart';
import 'package:aves/widgets/common/basic/draggable_scrollbar/notifications.dart';
import 'package:aves/widgets/common/basic/insets.dart';
import 'package:aves/widgets/common/basic/scaffold.dart';
import 'package:aves/widgets/common/behaviour/pop/double_back.dart';
import 'package:aves/widgets/common/behaviour/pop/scope.dart';
import 'package:aves/widgets/common/behaviour/pop/tv_navigation.dart';
import 'package:aves/widgets/common/extensions/build_context.dart';
import 'package:aves/widgets/common/identity/aves_fab.dart';
import 'package:aves/widgets/common/providers/query_provider.dart';
import 'package:aves/widgets/common/providers/selection_provider.dart';
import 'package:aves/widgets/common/tile_extent_controller.dart';
import 'package:aves/widgets/desktop/desktop_inspector.dart';
import 'package:aves/widgets/desktop/desktop_sidebar.dart';
import 'package:aves/widgets/desktop/desktop_top_bar.dart';
import 'package:aves/widgets/desktop/macos_drag_controller.dart';
import 'package:aves/widgets/desktop/macos_ui.dart';
import 'package:aves/widgets/desktop/macos_zoom_morph.dart';
import 'package:aves/widgets/navigation/drawer/app_drawer.dart';
import 'package:aves/widgets/navigation/nav_bar.dart';
import 'package:aves/widgets/navigation/nav_item_state.dart';
import 'package:aves/widgets/navigation/tv_rail.dart';
import 'package:aves/widgets/settings/settings_page.dart';
import 'package:aves/widgets/viewer/entry_viewer_page.dart';
import 'package:aves_model/aves_model.dart';
import 'package:collection/collection.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  /// On macOS, navigates IN-PLACE inside the persistent desktop shell (zero sidebar flicker,
  /// preserves expanded album tree & history stack) instead of destroying the window route.
  static void goToTopLevel({
    required BuildContext context,
    required CollectionSource source,
    required Set<CollectionFilter?>? filters,
    EntryPredicate? highlightTest,
  }) {
    if (Platform.isMacOS && _CollectionPageState._activeDesktopState != null && _CollectionPageState._activeDesktopState!.mounted) {
      final nav = Navigator.maybeOf(context);
      nav?.popUntil((route) => route.isFirst);
      _CollectionPageState._activeDesktopState!.navigateToFilters(
        (filters ?? {}).nonNulls.toSet(),
        highlightTest: highlightTest,
      );
      return;
    }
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
  static _CollectionPageState? _activeDesktopState;

  final Set<StreamSubscription> _subscriptions = {};
  late CollectionLens _collection;
  final StreamController<DraggableScrollbarEvent> _draggableScrollBarEventStreamController = StreamController.broadcast();

  // Persistent desktop shell state (modeled after nbonamy/foto WindowShell + HistoryModel)
  static const String _sidebarWidthPrefKey = 'aves_macos_sidebar_width_v3';
  static const String _sidebarCollapsedPrefKey = 'aves_macos_sidebar_collapsed_v1';
  static const double _defaultSidebarWidth = 242.0;
  static const double _minSidebarWidth = 204.0;
  static const double _maxSidebarWidth = 360.0;
  static double _cachedSidebarWidth = _defaultSidebarWidth;
  double _sidebarWidth = _cachedSidebarWidth;
  double _restoreSidebarWidth = _cachedSidebarWidth;
  static bool _cachedSidebarCollapsed = false;
  bool _sidebarCollapsed = _cachedSidebarCollapsed;
  bool _isResizingSidebar = false;
  static bool _cachedShowInspector = false;
  bool _showInspector = _cachedShowInspector;

  // Navigation history stack for Back / Forward (< / >) buttons
  final List<Set<CollectionFilter>> _navHistory = [];
  int _navHistoryIndex = 0;

  // Live grid context references for accurate keyboard nav & animated zoom
  BuildContext? _desktopSelectionContext;
  TileExtentController? _desktopExtentController;
  final MacosGridTransitionController _gridTransitionController = MacosGridTransitionController();
  int _desktopColumnCount = 5;
  int _lastWarmedEntryCount = 0;
  final FocusNode _searchFocusNode = FocusNode(debugLabel: 'desktop-toolbar-search');
  final TextEditingController _searchController = TextEditingController();

  bool get _canGoBack => _navHistoryIndex > 0;
  bool get _canGoForward => _navHistoryIndex < _navHistory.length - 1;

  @override
  void initState() {
    super.initState();
    _collection = CollectionLens(
      source: widget.source,
      filters: widget.filters,
    );
    _navHistory.add(Set<CollectionFilter>.from(_collection.filters.where((f) => !(f is QueryFilter && f.live))));
    _navHistoryIndex = 0;

    _subscriptions.add(
      settings.updateStream.where((event) => event.key == SettingKeys.enableBinKey).listen((_) {
        if (!settings.enableBin) {
          _collection.removeFilter(TrashFilter.instance);
        }
      }),
    );
    if (Platform.isMacOS) {
      _activeDesktopState = this;
      MacosFolderManager.instance.addListener(_onMacosFoldersChanged);
      MacosFolderManager.instance.init();
      _subscriptions.add(
        MacosFolderManager.instance.onExternalFolderChanges.listen((_) {
          if (!mounted) return;
          widget.source.init(scope: CollectionSource.fullScope);
        }),
      );
      HardwareKeyboard.instance.addHandler(_onGridHardwareKeyEvent);
      _loadSidebarWidth();
      widget.source.stateNotifier.addListener(_maybeWarmMacosThumbCache);
      _maybeWarmMacosThumbCache();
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
        if (saved != null && saved >= _minSidebarWidth) {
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

  void _maybeWarmMacosThumbCache() {
    if (!Platform.isMacOS) return;
    final entries = widget.source.visibleEntries;
    if (entries.isEmpty) return;
    // Wait until full library finishes loading (or more entries arrive) so ALL 1,234+ items warm on SSD!
    final ready = widget.source.stateNotifier.value == SourceState.ready;
    if (!ready && entries.length <= _lastWarmedEntryCount) return;
    if (entries.length <= _lastWarmedEntryCount) return;
    _lastWarmedEntryCount = entries.length;
    Timer(const Duration(milliseconds: 500), () {
      if (!mounted) return;
      MacosMediaFetchService.warmDiskCache(widget.source.visibleEntries, maxPixelSize: 384);
    });
  }

  void navigateToFilters(
    Set<CollectionFilter> filters, {
    bool recordHistory = true,
    EntryPredicate? highlightTest,
  }) {
    final normalized = Set<CollectionFilter>.from(filters);
    final current = _navHistory[_navHistoryIndex];
    final same = current.length == normalized.length && current.containsAll(normalized);

    if (!same) {
      _gridTransitionController.triggerViewSwitch();
    }

    if (recordHistory && !same) {
      if (_navHistoryIndex < _navHistory.length - 1) {
        _navHistory.removeRange(_navHistoryIndex + 1, _navHistory.length);
      }
      _navHistory.add(normalized);
      if (_navHistory.length > 50) {
        _navHistory.removeAt(0);
      }
      _navHistoryIndex = _navHistory.length - 1;
    }

    if (_searchController.text.isNotEmpty) {
      _searchController.clear();
    }
    _clearDesktopSelection();
    _collection.replaceFilters(normalized, keepLiveQuery: false);
    if (mounted) setState(() {});

    if (highlightTest != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final item = _collection.sortedEntries.firstWhereOrNull(highlightTest);
        if (item != null) {
          _desktopSelectionContext?.read<Selection<AvesEntry>>().setSelection({item});
          context.read<HighlightInfo>().trackItem(item, animate: true, highlightItem: item);
        }
      });
    }
  }

  void _goBack() {
    if (!_canGoBack) return;
    _navHistoryIndex--;
    navigateToFilters(_navHistory[_navHistoryIndex], recordHistory: false);
  }

  void _goForward() {
    if (!_canGoForward) return;
    _navHistoryIndex++;
    navigateToFilters(_navHistory[_navHistoryIndex], recordHistory: false);
  }

  void _openSettings() {
    Navigator.maybeOf(context)?.push(
      PageRouteBuilder(
        settings: const RouteSettings(name: SettingsPage.routeName),
        transitionDuration: const Duration(milliseconds: 200),
        reverseTransitionDuration: const Duration(milliseconds: 170),
        pageBuilder: (_, _, _) => const SettingsPage(),
        transitionsBuilder: (_, animation, _, child) {
          final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
          return FadeTransition(opacity: curved, child: child);
        },
      ),
    );
  }

  void _clearDesktopSelection() {
    final ctx = _desktopSelectionContext;
    if (ctx == null || !ctx.mounted) return;
    final sel = ctx.read<Selection<AvesEntry>>();
    if (sel.isSelecting) sel.browse();
  }

  void _onMacosFoldersChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    if (Platform.isMacOS) {
      if (identical(_activeDesktopState, this)) {
        _activeDesktopState = null;
      }
      widget.source.stateNotifier.removeListener(_maybeWarmMacosThumbCache);
      MacosFolderManager.instance.removeListener(_onMacosFoldersChanged);
      HardwareKeyboard.instance.removeHandler(_onGridHardwareKeyEvent);
    }
    _searchFocusNode.dispose();
    _searchController.dispose();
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

  /// Single unified macOS keyboard controller (zero duplicate CallbackShortcuts!)
  bool _onGridHardwareKeyEvent(KeyEvent event) {
    if (!mounted) return false;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return false;
    if (ModalRoute.of(context)?.isCurrent != true) return false;
    if (_isTypingInTextField()) return false;

    final key = event.logicalKey;
    final meta = HardwareKeyboard.instance.isMetaPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    final alt = HardwareKeyboard.instance.isAltPressed;
    final selCtx = _desktopSelectionContext;
    final selection = (selCtx != null && selCtx.mounted) ? selCtx.read<Selection<AvesEntry>>() : null;

    // ---- Command (⌘) shortcuts ----
    if (meta) {
      if (key == LogicalKeyboardKey.keyI) {
        setState(() {
          _showInspector = !_showInspector;
          _cachedShowInspector = _showInspector;
        });
        return true;
      }
      if (key == LogicalKeyboardKey.backslash || (alt && key == LogicalKeyboardKey.keyS)) {
        _toggleSidebar();
        return true;
      }
      if (key == LogicalKeyboardKey.keyF) {
        _searchFocusNode.requestFocus();
        return true;
      }
      if (key == LogicalKeyboardKey.comma) {
        _openSettings();
        return true;
      }
      if (key == LogicalKeyboardKey.bracketLeft) {
        _goBack();
        return true;
      }
      if (key == LogicalKeyboardKey.bracketRight) {
        _goForward();
        return true;
      }
      if (key == LogicalKeyboardKey.keyA && selection != null) {
        selection.setSelection(_collection.sortedEntries);
        return true;
      }
      if (key == LogicalKeyboardKey.keyO) {
        () async {
          if (await MacosFolderManager.instance.chooseSingleFolder()) {
            await _reloadForMacosFolders();
          }
        }();
        return true;
      }
      if (key == LogicalKeyboardKey.keyR) {
        widget.source.init(scope: CollectionSource.fullScope);
        showMacosToast(context, '正在重新扫描图库…', icon: Icons.refresh_rounded);
        return true;
      }
      if (key == LogicalKeyboardKey.equal ||
          key == LogicalKeyboardKey.add ||
          key == LogicalKeyboardKey.numpadAdd ||
          event.physicalKey == PhysicalKeyboardKey.equal ||
          event.physicalKey == PhysicalKeyboardKey.numpadAdd) {
        _zoomInStep();
        return true;
      }
      if (key == LogicalKeyboardKey.minus ||
          key == LogicalKeyboardKey.underscore ||
          key == LogicalKeyboardKey.numpadSubtract ||
          event.physicalKey == PhysicalKeyboardKey.minus ||
          event.physicalKey == PhysicalKeyboardKey.numpadSubtract) {
        _zoomOutStep();
        return true;
      }
      if (key == LogicalKeyboardKey.backspace && selection != null && selection.selectedItemCount > 0 && selCtx != null) {
        EntrySetActionDelegate().onActionSelected(selCtx, EntrySetAction.delete);
        return true;
      }
      return false;
    }

    // ---- Non-modifier desktop navigation & quick actions ----
    if (key == LogicalKeyboardKey.arrowRight) {
      _stepDesktopSelection(1, extend: shift);
      return true;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      _stepDesktopSelection(-1, extend: shift);
      return true;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _stepDesktopSelection(_desktopColumnCount.clamp(1, 20), extend: shift);
      return true;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _stepDesktopSelection(-_desktopColumnCount.clamp(1, 20), extend: shift);
      return true;
    }
    if (key == LogicalKeyboardKey.home && _collection.sortedEntries.isNotEmpty && selection != null) {
      final first = _collection.sortedEntries.first;
      selection.setSelection({first});
      context.read<HighlightInfo>().trackItem(first, animate: true, highlightItem: null);
      return true;
    }
    if (key == LogicalKeyboardKey.end && _collection.sortedEntries.isNotEmpty && selection != null) {
      final last = _collection.sortedEntries.last;
      selection.setSelection({last});
      context.read<HighlightInfo>().trackItem(last, animate: true, highlightItem: null);
      return true;
    }
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.space) {
      _openDesktopSelection();
      return true;
    }
    if (key == LogicalKeyboardKey.keyF && selection != null && selection.selectedItemCount > 0) {
      _toggleFavouriteForSelection(selection.selectedItems);
      return true;
    }
    if (key == LogicalKeyboardKey.keyR && selection != null && selection.selectedItemCount > 0 && selCtx != null) {
      EntrySetActionDelegate().onActionSelected(selCtx, shift ? EntrySetAction.rotateCCW : EntrySetAction.rotateCW);
      return true;
    }
    if ((key == LogicalKeyboardKey.delete || key == LogicalKeyboardKey.backspace) &&
        selection != null &&
        selection.selectedItemCount > 0 &&
        selCtx != null) {
      EntrySetActionDelegate().onActionSelected(selCtx, EntrySetAction.delete);
      return true;
    }
    if (key == LogicalKeyboardKey.escape) {
      if (_searchController.text.isNotEmpty) {
        _searchController.clear();
        _collection.setLiveQuery('');
        return true;
      }
      if (selection != null && selection.isSelecting) {
        selection.browse();
        return true;
      }
    }
    return false;
  }

  Future<void> _toggleFavouriteForSelection(Set<AvesEntry> selected) async {
    final allFav = selected.every(favourites.isFavourite);
    if (allFav) {
      await favourites.removeEntries(selected);
      if (mounted) showMacosToast(context, '已取消收藏 ${selected.length} 张照片', icon: Icons.favorite_border_rounded);
    } else {
      await favourites.add(selected);
      if (mounted) showMacosToast(context, '已收藏 ${selected.length} 张照片', icon: Icons.favorite_rounded);
    }
  }

  void _stepDesktopSelection(int delta, {bool extend = false}) {
    final entries = _collection.sortedEntries;
    final selCtx = _desktopSelectionContext;
    if (entries.isEmpty || selCtx == null || !selCtx.mounted) return;
    final selection = selCtx.read<Selection<AvesEntry>>();

    int currentIndex = -1;
    if (selection.selectedItems.isNotEmpty) {
      currentIndex = entries.indexOf(selection.selectedItems.last);
    }
    final nextIndex = currentIndex < 0
        ? (delta >= 0 ? 0 : entries.length - 1)
        : (currentIndex + delta).clamp(0, entries.length - 1);
    final target = entries[nextIndex];

    if (extend && selection.selectedItems.isNotEmpty) {
      selection.addToSelection({target});
    } else {
      selection.setSelection({target});
    }
    context.read<HighlightInfo>().trackItem(target, animate: true, highlightItem: null);
  }

  Future<void> _openDesktopSelection() async {
    final entries = _collection.sortedEntries;
    if (entries.isEmpty) return;
    final selCtx = _desktopSelectionContext;
    final selection = (selCtx != null && selCtx.mounted) ? selCtx.read<Selection<AvesEntry>>() : null;
    final entry = (selection != null && selection.selectedItems.isNotEmpty)
        ? selection.selectedItems.first
        : entries.first;

    final viewerCollection = _collection.copyWith(listenToSource: false);
    final lastViewed = await Navigator.maybeOf(context)?.push<AvesEntry>(
      PageRouteBuilder<AvesEntry>(
        opaque: false,
        settings: const RouteSettings(name: EntryViewerPage.routeName),
        transitionDuration: const Duration(milliseconds: 190),
        reverseTransitionDuration: const Duration(milliseconds: 170),
        pageBuilder: (context, _, _) => EntryViewerPage(
          collection: viewerCollection,
          initialEntry: entry,
        ),
        transitionsBuilder: (context, animation, _, child) {
          final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
          return FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.975, end: 1.0).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
    if (mounted && lastViewed != null && selection != null && _collection.sortedEntries.contains(lastViewed)) {
      selection.setSelection({lastViewed});
      context.read<HighlightInfo>().trackItem(lastViewed, animate: false, highlightItem: null);
    }
  }

  void _zoomInStep() {
    final controller = _desktopExtentController;
    if (controller != null) {
      controller.stepColumnCount(-1);
    } else {
      final current = settings.getTileExtent(CollectionPage.routeName);
      settings.setTileExtent(CollectionPage.routeName, ((current <= 0 ? 150.0 : current) + 32).clamp(64.0, 300.0));
    }
  }

  void _zoomOutStep() {
    final controller = _desktopExtentController;
    if (controller != null) {
      controller.stepColumnCount(1);
    } else {
      final current = settings.getTileExtent(CollectionPage.routeName);
      settings.setTileExtent(CollectionPage.routeName, ((current <= 0 ? 150.0 : current) - 32).clamp(64.0, 300.0));
    }
  }

  @override
  Widget build(BuildContext context) {
    return SelectionProvider<AvesEntry>(
      toSelectableItems: (entry) => entry.toSelectableItems(),
      child: ChangeNotifierProvider<CollectionLens>.value(
        value: _collection,
        child: Builder(
          builder: (context) {
            if (Platform.isMacOS) {
              _desktopSelectionContext = context;
            }
            if (settings.useTvLayout) return _buildTelevisionPage(context);
            if (_isDesktopWide(context)) return _buildDesktopPage(context);
            return _buildMobilePage(context);
          },
        ),
      ),
    );
  }

  bool _isDesktopWide(BuildContext context) => Platform.isMacOS;

  Future<void> _reloadForMacosFolders() async {
    await localMediaDb.clearEntries();
    widget.source.clearEntries();
    await widget.source.init(scope: CollectionSource.fullScope);
    if (mounted) setState(() {});
  }

  Widget _buildDesktopPage(BuildContext context) {
    final canNavigate = context.select<ValueNotifier<AppMode>, bool>((v) => v.value.canNavigate);
    final hasFolders = MacosFolderManager.instance.hasFolders;
    final palette = MacosPalette.of(context);

    return PlatformMenuBar(
      menus: [
        PlatformMenu(
          label: 'Aves',
          menus: [
            PlatformMenuItemGroup(
              members: [
                PlatformMenuItem(
                  label: '偏好设置…',
                  onSelected: _openSettings,
                ),
              ],
            ),
            const PlatformMenuItemGroup(
              members: [
                PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.hide),
                PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.hideOtherApplications),
                PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.showAllApplications),
              ],
            ),
            const PlatformMenuItemGroup(
              members: [
                PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.quit),
              ],
            ),
          ],
        ),
        PlatformMenu(
          label: '文件',
          menus: [
            PlatformMenuItem(
              label: '选择图片文件夹…',
              onSelected: () async {
                if (await MacosFolderManager.instance.chooseSingleFolder()) {
                  await _reloadForMacosFolders();
                }
              },
            ),
            PlatformMenuItem(
              label: '重新扫描图库',
              onSelected: () {
                widget.source.init(scope: CollectionSource.fullScope);
                showMacosToast(context, '正在重新扫描图库…', icon: Icons.refresh_rounded);
              },
            ),
          ],
        ),
        PlatformMenu(
          label: '显示',
          menus: [
            PlatformMenuItem(
              label: _sidebarCollapsed ? '显示左侧边栏' : '隐藏左侧边栏',
              onSelected: _toggleSidebar,
            ),
            PlatformMenuItem(
              label: _showInspector ? '隐藏照片信息栏' : '显示照片信息栏',
              onSelected: () {
                setState(() {
                  _showInspector = !_showInspector;
                  _cachedShowInspector = _showInspector;
                });
              },
            ),
            PlatformMenuItemGroup(
              members: [
                PlatformMenuItem(label: '放大缩略图', onSelected: _zoomInStep),
                PlatformMenuItem(label: '缩小缩略图', onSelected: _zoomOutStep),
              ],
            ),
            PlatformMenuItemGroup(
              members: [
                PlatformMenuItem(
                  label: settings.themeBrightness == AvesThemeBrightness.light ? '切换到深色外观' : '切换到浅色外观',
                  onSelected: () {
                    settings.themeBrightness = settings.themeBrightness == AvesThemeBrightness.light
                        ? AvesThemeBrightness.dark
                        : AvesThemeBrightness.light;
                  },
                ),
                const PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.toggleFullScreen),
              ],
            ),
          ],
        ),
        const PlatformMenu(
          label: '窗口',
          menus: [
            PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.minimizeWindow),
            PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.zoomWindow),
            PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.arrangeWindowsInFront),
          ],
        ),
      ],
      child: NotificationListener<DraggableScrollbarNotification>(
      onNotification: (notification) {
        _draggableScrollBarEventStreamController.add(notification.event);
        return false;
      },
      child: AvesScaffold(
        backgroundColor: palette.canvasBg,
        body: Stack(
          children: [
            Row(
              children: [
                if (canNavigate) ...[
                  AnimatedContainer(
                    duration: _isResizingSidebar ? Duration.zero : const Duration(milliseconds: 240),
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
                          onNavigateFilters: (filters) => navigateToFilters(filters),
                          onFoldersChanged: _reloadForMacosFolders,
                          onOpenSettings: _openSettings,
                        ),
                      ),
                    ),
                  ),
                  AnimatedContainer(
                    duration: _isResizingSidebar ? Duration.zero : const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    width: _sidebarCollapsed ? 0 : 0.75,
                    color: palette.divider,
                  ),
                ],
                Expanded(
                  child: Stack(
                    children: [
                      Column(
                        children: [
                          DesktopTopBar(
                            collection: _collection,
                            onFoldersChanged: _reloadForMacosFolders,
                            onRefresh: () {
                              widget.source.init(scope: CollectionSource.fullScope);
                              showMacosToast(context, '正在重新扫描图库…', icon: Icons.refresh_rounded);
                            },
                            onOpenSettings: _openSettings,
                            showInspector: _showInspector,
                            sidebarCollapsed: canNavigate ? _sidebarCollapsed : false,
                            canGoBack: _canGoBack,
                            canGoForward: _canGoForward,
                            onGoBack: _goBack,
                            onGoForward: _goForward,
                            onToggleInspector: () {
                              setState(() {
                                _showInspector = !_showInspector;
                                _cachedShowInspector = _showInspector;
                              });
                            },
                            onZoomInStep: _zoomInStep,
                            onZoomOutStep: _zoomOutStep,
                            onLayoutWillChange: _gridTransitionController.triggerLayoutSwitch,
                            searchFocusNode: _searchFocusNode,
                            searchController: _searchController,
                          ),
                          Expanded(
                            child: hasFolders
                                ? GestureDetector(
                                    behavior: HitTestBehavior.translucent,
                                    onTap: _clearDesktopSelection,
                                    child: MacosGridTransitionLayer(
                                      controller: _gridTransitionController,
                                      child: _buildBody(context),
                                    ),
                                  )
                                : _buildChooseFolderPrompt(context),
                          ),
                        ],
                      ),
                      // Sleek floating bottom multi-select pill (appears ONLY when 2+ items selected)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 18,
                        child: Center(
                          child: DesktopMultiSelectBar(collection: _collection),
                        ),
                      ),
                    ],
                  ),
                ),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  width: _showInspector ? 0.75 : 0,
                  color: palette.divider,
                ),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  width: _showInspector ? 300 : 0,
                  child: ClipRect(
                    child: OverflowBox(
                      alignment: Alignment.topRight,
                      minWidth: 300,
                      maxWidth: 300,
                      child: Builder(
                        builder: (ctx) {
                          final selection = ctx.watch<Selection<AvesEntry>>();
                          final selected = selection.selectedItems;
                          final inspectorEntry = selected.isNotEmpty ? selected.last : null;
                          return DesktopInspectorPanel(
                            entry: inspectorEntry,
                            selectedEntries: selected,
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
                    ),
                  ),
                ),
              ],
            ),

            // Draggable sidebar splitter (drags all the way left to auto-collapse smoothly!)
            if (canNavigate && !_sidebarCollapsed)
              Positioned(
                left: (_sidebarWidth - 4).clamp(0.0, double.infinity),
                top: 0,
                bottom: 0,
                width: 9,
                child: MacosSplitResizer(
                  onDragStart: () => setState(() => _isResizingSidebar = true),
                  onDragDelta: (dx) {
                    final next = _sidebarWidth + dx;
                    if (next <= 110.0) {
                      setState(() {
                        _restoreSidebarWidth = _sidebarWidth.clamp(_minSidebarWidth, _maxSidebarWidth);
                        _sidebarCollapsed = true;
                        _isResizingSidebar = false;
                        MacosDesktopDragController.instance.sidebarRightEdge = 0;
                      });
                      _saveSidebarCollapsed();
                    } else {
                      setState(() {
                        _sidebarWidth = next.clamp(110.0, _maxSidebarWidth);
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

            // Circular 36pt macOS 26 Photos sidebar toggle button:
            // Positioned at right edge inside sidebar header when open, sliding smoothly beside traffic lights when collapsed!
            if (canNavigate)
              AnimatedPositioned(
                duration: _isResizingSidebar ? Duration.zero : const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                left: _sidebarCollapsed ? 82 : (_sidebarWidth - 48).clamp(82.0, double.infinity),
                top: 11,
                child: MacosSidebarToggleButton(
                  collapsed: _sidebarCollapsed,
                  onPressed: _toggleSidebar,
                ),
              ),
          ],
        ),
        resizeToAvoidBottomInset: false,
        extendBody: true,
      ),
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
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: palette.isDark ? 0.3 : 0.06),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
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
                'Aves 只会扫描并显示你指定的文件夹里的图片，\n不会混入桌面或下载目录里的无关文件。',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: palette.secondaryText, height: 1.5),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: palette.accent,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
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

    return QueryProvider(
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
                child: CollectionGrid(
                  key: const Key('collection-grid'),
                  settingsRouteKey: CollectionPage.routeName,
                  onExtentControllerReady: (c) => _desktopExtentController = c,
                  onColumnCountChanged: (cols) => _desktopColumnCount = cols,
                  transitionController: Platform.isMacOS ? _gridTransitionController : null,
                ),
              ),
            ),
          );
        },
      ),
    );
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
