import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui';

import 'package:aves/app_mode.dart';
import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/entry/extensions/catalog.dart';
import 'package:aves/model/entry/extensions/location.dart';
import 'package:aves/model/entry/extensions/props.dart';
import 'package:aves/model/settings/settings.dart';
import 'package:aves/model/source/collection_lens.dart';
import 'package:aves/services/common/services.dart';
import 'package:aves/theme/durations.dart';
import 'package:aves/widgets/aves_app.dart';
import 'package:aves/widgets/common/behaviour/springy_scroll_physics.dart';
import 'package:aves/widgets/common/extensions/theme.dart';
import 'package:aves/widgets/viewer/action/entry_action_delegate.dart';
import 'package:aves/widgets/viewer/controls/controller.dart';
import 'package:aves/widgets/viewer/controls/intents.dart';
import 'package:aves/widgets/viewer/controls/notifications.dart';
import 'package:aves/widgets/viewer/controls/shortcuts.dart';
import 'package:aves/widgets/viewer/entry_horizontal_pager.dart';
import 'package:aves/widgets/viewer/info/info_page.dart';
import 'package:aves/widgets/viewer/multipage/conductor.dart';
import 'package:aves/widgets/viewer/video/conductor.dart';
import 'package:aves/widgets/viewer/view/conductor.dart';
import 'package:aves_magnifier/aves_magnifier.dart';
import 'package:aves_model/aves_model.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class const ViewerVerticalPageView({
  super.key,
  required final CollectionLens? collection,
  required final ValueNotifier<AvesEntry?> entryNotifier,
  required final ViewerController viewerController,
  required final Animation<double> overlayOpacity,
  required final PageController verticalPager,
  required final PageController horizontalPager,
  required final void Function(int page) onVerticalPageChanged,
  required final void Function(int page) onHorizontalPageChanged,
  required final VoidCallback onImagePageRequested,
  required final void Function(AvesEntry mainEntry, AvesEntry? pageEntry) onViewDisposed,
}) extends StatefulWidget {
  // critically damped spring (ratio = 1) a bit stiffer than `ScrollPhysics._kDefaultSpring`
  static final spring = SpringDescription.withDampingRatio(
    mass: 0.5,
    stiffness: 140.0,
    ratio: 1.0,
  );

  @override
  State<ViewerVerticalPageView> createState() => _ViewerVerticalPageViewState();
}

class _ViewerVerticalPageViewState extends State<ViewerVerticalPageView> {
  final Set<StreamSubscription> _subscriptions = {};
  final ValueNotifier<double> _backgroundOpacityNotifier = ValueNotifier(1);
  final ValueNotifier<bool> _isVerticallyScrollingNotifier = ValueNotifier(false);
  final ValueNotifier<double> _infoPageInViewNotifier = ValueNotifier(0);
  final ValueNotifier<bool> _isImageFocusedNotifier = ValueNotifier(true);
  Timer? _verticalScrollMonitoringTimer;
  AvesEntry? _oldEntry;
  Future<double>? _systemBrightness;

  CollectionLens? get collection => widget.collection;

  bool get hasCollection => collection != null;

  AvesEntry? get entry => widget.entryNotifier.value;

  PageController get verticalPager => widget.verticalPager;

  PageController get horizontalPager => widget.horizontalPager;

  static const double maximumBrightness = 1.0;

  @override
  void initState() {
    super.initState();
    _registerWidget(widget);

    if (Platform.isMacOS) {
      HardwareKeyboard.instance.addHandler(_onHardwareKeyEvent);
    }

    if (settings.maxBrightness == MaxBrightness.viewerOnly) {
      _systemBrightness = AvesApp.screenBrightness?.system;
    }
  }

  @override
  void didUpdateWidget(covariant ViewerVerticalPageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _unregisterWidget(oldWidget);
    _registerWidget(widget);
  }

  @override
  void dispose() {
    if (Platform.isMacOS) {
      HardwareKeyboard.instance.removeHandler(_onHardwareKeyEvent);
    }
    _unregisterWidget(widget);
    _stopScrollMonitoringTimer();
    _backgroundOpacityNotifier.dispose();
    _isVerticallyScrollingNotifier.dispose();
    _infoPageInViewNotifier.dispose();
    _isImageFocusedNotifier.dispose();
    super.dispose();
  }

  bool _isTypingInTextField() {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return false;
    return focusContext.widget is EditableText || focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool _onHardwareKeyEvent(KeyEvent event) {
    if (!mounted) return false;
    final isRepeat = event is KeyRepeatEvent;
    if (event is! KeyDownEvent && !isRepeat) return false;
    if (ModalRoute.of(context)?.isCurrent != true) return false;
    if (_isTypingInTextField()) return false;

    final key = event.logicalKey;
    final meta = HardwareKeyboard.instance.isMetaPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;

    // ---- Zoom shortcuts (⌘+ / ⌘- / ⌘0 / ⌘1 and bare + / - / 0) ----
    if (key == LogicalKeyboardKey.equal ||
        key == LogicalKeyboardKey.add ||
        key == LogicalKeyboardKey.numpadAdd ||
        (meta && event.physicalKey == PhysicalKeyboardKey.equal)) {
      widget.viewerController.triggerZoom(ViewerZoomAction.zoomIn);
      return true;
    }
    if (key == LogicalKeyboardKey.minus ||
        key == LogicalKeyboardKey.underscore ||
        key == LogicalKeyboardKey.numpadSubtract ||
        (meta && event.physicalKey == PhysicalKeyboardKey.minus)) {
      widget.viewerController.triggerZoom(ViewerZoomAction.zoomOut);
      return true;
    }
    if (key == LogicalKeyboardKey.digit0 || key == LogicalKeyboardKey.numpad0) {
      widget.viewerController.triggerZoom(ViewerZoomAction.resetFit);
      return true;
    }
    if (meta && (key == LogicalKeyboardKey.digit1 || key == LogicalKeyboardKey.numpad1)) {
      widget.viewerController.triggerZoom(ViewerZoomAction.actualSize);
      return true;
    }

    if (key == LogicalKeyboardKey.arrowLeft) {
      _goToHorizontalPage(-1, animate: false, isRepeat: isRepeat);
      return true;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      _goToHorizontalPage(1, animate: false, isRepeat: isRepeat);
      return true;
    }
    if (key == LogicalKeyboardKey.home && !isRepeat && hasCollection) {
      _goToHorizontalPageByAbsoluteIndex(0);
      return true;
    }
    if (key == LogicalKeyboardKey.end && !isRepeat && hasCollection && collection!.entryCount > 0) {
      _goToHorizontalPageByAbsoluteIndex(collection!.entryCount - 1);
      return true;
    }
    if (key == LogicalKeyboardKey.escape) {
      Navigator.maybeOf(context)?.pop<AvesEntry?>(entry);
      return true;
    }
    if (key == LogicalKeyboardKey.keyI) {
      ShowInfoPageNotification().dispatch(context);
      return true;
    }
    if (key == LogicalKeyboardKey.keyF && !meta) {
      _onEntryActionIntent(EntryAction.toggleFavourite);
      return true;
    }
    if (key == LogicalKeyboardKey.keyR && !meta) {
      _onEntryActionIntent(shift ? EntryAction.rotateCCW : EntryAction.rotateCW);
      return true;
    }
    if (key == LogicalKeyboardKey.delete || (meta && key == LogicalKeyboardKey.backspace)) {
      _onEntryActionIntent(EntryAction.delete);
      return true;
    }
    if (key == LogicalKeyboardKey.space) {
      final _entry = entry;
      if (_entry != null && _entry.isVideo) {
        _onPlayPauseIntent(const PlayPauseIntent.toggle());
      } else {
        Navigator.maybeOf(context)?.pop<AvesEntry?>(entry);
      }
      return true;
    }
    return false;
  }

  void _goToHorizontalPageByAbsoluteIndex(int index) {
    if (!horizontalPager.hasClients || collection == null || collection!.entryCount == 0) return;
    final target = index.clamp(0, collection!.entryCount - 1);
    _pendingHorizontalPage = target;
    horizontalPager.jumpToPage(target);
  }

  void _registerWidget(ViewerVerticalPageView widget) {
    _subscriptions.add(
      widget.viewerController.showNextCommands.listen((event) {
        _goToHorizontalPage(1, animate: true);
      }),
    );
    _subscriptions.add(
      widget.viewerController.overlayCommands.listen((event) {
        ToggleOverlayNotification(visible: event.visible).dispatch(context);
      }),
    );
    widget.verticalPager.addListener(_onVerticalPageControllerChanged);
    widget.entryNotifier.addListener(_onEntryChanged);
    if (_oldEntry != entry) _onEntryChanged();
  }

  void _unregisterWidget(ViewerVerticalPageView widget) {
    _subscriptions
      ..forEach((sub) => sub.cancel())
      ..clear();
    widget.verticalPager.removeListener(_onVerticalPageControllerChanged);
    widget.entryNotifier.removeListener(_onEntryChanged);
    _oldEntry?.visualChangeNotifier.removeListener(_onVisualChanged);
  }

  @override
  Widget build(BuildContext context) {
    // fake page for opacity transition between collection and viewer
    const transitionPage = SizedBox();

    final pages = [
      transitionPage,
      _buildImagePage(),
    ];

    final appMode = context.read<ValueNotifier<AppMode>>().value;
    if (!<AppMode>{.screenSaver, .slideshow}.contains(appMode)) {
      final infoPage = NotificationListener<ShowImageNotification>(
        onNotification: (notification) {
          widget.onImagePageRequested();
          return true;
        },
        child: ValueListenableBuilder<double>(
          valueListenable: _infoPageInViewNotifier,
          builder: (context, inView, child) {
            return Visibility(
              visible: inView > 0,
              child: child!,
            );
          },
          child: FocusScope(
            child: InfoPage(
              collection: collection,
              entryNotifier: widget.entryNotifier,
              isScrollingNotifier: _isVerticallyScrollingNotifier,
              pageInViewNotifier: _infoPageInViewNotifier,
            ),
          ),
        ),
      );

      pages.add(infoPage);
    }

    return ValueListenableBuilder<double>(
      valueListenable: _backgroundOpacityNotifier,
      builder: (context, backgroundOpacity, child) {
        return ValueListenableBuilder<double>(
          valueListenable: widget.overlayOpacity,
          builder: (context, overlayOpacity, child) {
            final background = Theme.of(context).isDark ? Colors.black : Color.lerp(Colors.black, Colors.white, overlayOpacity)!;
            return Container(
              color: background.withValues(alpha: backgroundOpacity),
              child: child,
            );
          },
          child: child,
        );
      },
      child: Builder(
        builder: (context) {
          final pageView = PageView(
            // key is expected by test driver
            key: const Key('vertical-pageview'),
            scrollDirection: Axis.vertical,
            controller: verticalPager,
            physics: MagnifierScrollerPhysics(
              gestureSettings: MediaQuery.gestureSettingsOf(context),
              parent: SpringyScrollPhysics(
                spring: ViewerVerticalPageView.spring,
              ),
            ),
            onPageChanged: widget.onVerticalPageChanged,
            children: pages,
          );
          if (!Platform.isMacOS) return pageView;
          return ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(
              dragDevices: {
                ...ScrollConfiguration.of(context).dragDevices,
                PointerDeviceKind.mouse,
              },
            ),
            child: pageView,
          );
        },
      ),
    );
  }

  Widget _buildImagePage() {
    final useTvLayout = settings.useTvLayout;

    Map<ShortcutActivator, Intent>? shortcuts = {
      ...ViewerShortcuts.entryActions,
      ...ViewerShortcuts.desktop,
      ...ViewerShortcuts.media,
      const SingleActivator(LogicalKeyboardKey.arrowUp): useTvLayout ? const TvShowLessInfoIntent() : const LeaveIntent(),
      const SingleActivator(LogicalKeyboardKey.arrowDown): useTvLayout ? const TvShowMoreInfoIntent() : const ShowInfoIntent(),
    };

    Widget? child;
    if (hasCollection) {
      shortcuts.addAll(const {
        SingleActivator(LogicalKeyboardKey.arrowLeft): ShowPreviousIntent(),
        SingleActivator(LogicalKeyboardKey.arrowRight): ShowNextIntent(),
      });
      child = MultiEntryScroller(
        collection: collection!,
        viewerController: widget.viewerController,
        pageController: horizontalPager,
        onPageChanged: widget.onHorizontalPageChanged,
        onViewDisposed: widget.onViewDisposed,
      );
    } else if (entry != null) {
      child = SingleEntryScroller(
        viewerController: widget.viewerController,
        entry: entry!,
      );
    }
    if (child != null) {
      if (settings.useTvLayout) {
        child = ValueListenableBuilder<bool>(
          valueListenable: _isImageFocusedNotifier,
          builder: (context, isImageFocused, child) {
            return AnimatedScale(
              scale: isImageFocused ? 1 : .6,
              curve: Curves.fastOutSlowIn,
              duration: context.select<DurationsData, Duration>((v) => v.tvImageFocusAnimation),
              child: child!,
            );
          },
          child: child,
        );
      }

      // handle mouse wheel (hover prev/next arrows & back pill are rendered cleanly by MacosViewerChrome on macOS)
      child = Listener(
        onPointerSignal: _onPointerSignal,
        child: child,
      );

      return FocusableActionDetector(
        autofocus: true,
        shortcuts: shortcuts,
        actions: {
          ShowPreviousIntent: CallbackAction<Intent>(onInvoke: (intent) => _goToHorizontalPage(-1, animate: false)),
          ShowNextIntent: CallbackAction<Intent>(onInvoke: (intent) => _goToHorizontalPage(1, animate: false)),
          LeaveIntent: CallbackAction<Intent>(onInvoke: (intent) => Navigator.maybeOf(context)?.pop()),
          ShowInfoIntent: CallbackAction<Intent>(onInvoke: (intent) => ShowInfoPageNotification().dispatch(context)),
          TvShowLessInfoIntent: CallbackAction<Intent>(onInvoke: (intent) => TvShowLessInfoNotification().dispatch(context)),
          TvShowMoreInfoIntent: CallbackAction<Intent>(onInvoke: (intent) => TvShowMoreInfoNotification().dispatch(context)),
          PlayPauseIntent: CallbackAction<PlayPauseIntent>(onInvoke: _onPlayPauseIntent),
          EntryActionIntent: CallbackAction<EntryActionIntent>(onInvoke: (intent) => _onEntryActionIntent(intent.action)),
          ActivateIntent: CallbackAction<Intent>(
            onInvoke: (intent) {
              if (useTvLayout) {
                final _entry = entry;
                if (_entry != null && _entry.isVideo) {
                  // address `TV-PC` requirement from https://developer.android.com/docs/quality-guidelines/tv-app-quality
                  final controller = context.read<VideoConductor>().getController(_entry);
                  if (controller != null) {
                    VideoActionNotification(
                      controller: controller,
                      entry: _entry,
                      action: EntryAction.videoTogglePlay,
                    ).dispatch(context);
                  }
                } else {
                  const ToggleOverlayNotification().dispatch(context);
                }
              }
              return null;
            },
          ),
        },
        onFocusChange: (focused) => _isImageFocusedNotifier.value = focused,
        child: child,
      );
    }
    return const SizedBox();
  }

  DateTime _lastWheelNav = DateTime.fromMillisecondsSinceEpoch(0);

  bool _isCurrentEntryZoomedIn() {
    final current = entry;
    if (current == null) return false;
    final ctrl = context.read<ViewStateConductor>().getController(current);
    final vs = ctrl?.viewState;
    final scale = vs?.scale;
    final vp = vs?.viewportSize;
    final content = vs?.contentSize;
    if (scale == null || vp == null || content == null || vp.isEmpty || content.isEmpty) return false;
    final fitScale = min(vp.width / content.width, vp.height / content.height);
    return scale > fitScale * 1.04;
  }

  void _onPointerSignal(PointerSignalEvent event) {
    // use the resolver so that the pager scrollable does not handle the pointer
    GestureBinding.instance.pointerSignalResolver.register(event, (event) {
      if (event is PointerScrollEvent) {
        if (Platform.isMacOS && HardwareKeyboard.instance.isMetaPressed) {
          final dy = event.scrollDelta.dy;
          if (dy.abs() >= 4) {
            widget.viewerController.triggerZoom(dy < 0 ? ViewerZoomAction.zoomIn : ViewerZoomAction.zoomOut);
          }
          return;
        }
        // Do not accidentally flip photos while zoomed into an illustration
        if (Platform.isMacOS && _isCurrentEntryZoomedIn()) return;

        final now = DateTime.now();
        if (now.difference(_lastWheelNav).inMilliseconds < 180) return;
        final delta = event.scrollDelta.dy.abs() >= event.scrollDelta.dx.abs() ? event.scrollDelta.dy : event.scrollDelta.dx;
        if (delta.abs() >= 12) {
          _lastWheelNav = now;
          _goToHorizontalPage(delta.sign.round(), animate: Platform.isMacOS);
        }
      }
    });
  }

  void _onEntryActionIntent(EntryAction action) {
    final mainEntry = entry;
    if (mainEntry != null) {
      AvesEntry? pageEntry;
      final multiPageController = context.read<MultiPageConductor>().getController(mainEntry);
      if (multiPageController != null) {
        pageEntry = multiPageController.info?.getPageEntryByIndex(multiPageController.page);
      }
      final appMode = context.read<ValueNotifier<AppMode>>().value;
      final actionDelegate = EntryActionDelegate(mainEntry, pageEntry ?? mainEntry, collection);
      if (actionDelegate.isVisible(appMode: appMode, action: action) && actionDelegate.canApply(action)) {
        actionDelegate.onActionSelected(context, action);
      }
    }
  }

  int? _pendingHorizontalPage;
  DateTime _lastNavAt = DateTime.fromMillisecondsSinceEpoch(0);

  void _goToHorizontalPage(int delta, {required bool animate, bool isRepeat = false}) {
    if (!horizontalPager.hasClients) return;

    final _collection = collection;
    if (_collection == null || _collection.entryCount == 0) return;

    final now = DateTime.now();
    final elapsedMs = now.difference(_lastNavAt).inMilliseconds;
    _lastNavAt = now;

    // On rapid key repeats or fast taps, track logical page so PageController never drops or re-animates steps
    final currentPage = (isRepeat || elapsedMs < 240)
        ? (_pendingHorizontalPage ?? horizontalPager.page?.round() ?? 0)
        : (horizontalPager.page?.round() ?? 0);

    var target = currentPage + delta;
    if (!widget.viewerController.repeat) {
      target = target.clamp(0, _collection.entryCount - 1);
    } else if (target < 0) {
      target = _collection.entryCount - 1;
    } else if (target >= _collection.entryCount) {
      target = 0;
    }

    _pendingHorizontalPage = target;
    if (animate && !isRepeat && elapsedMs >= 240) {
      horizontalPager.animateToPage(
        target,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOutCubic,
      );
    } else {
      horizontalPager.jumpToPage(target);
    }
  }

  void _onVerticalPageControllerChanged() {
    _updateInfoPageInView();

    final page = verticalPager.page!;
    final opacity = min(1.0, page);
    _backgroundOpacityNotifier.value = opacity * opacity;

    if (settings.maxBrightness == MaxBrightness.viewerOnly) {
      _systemBrightness?.then((system) {
        final value = lerpDouble(maximumBrightness, system, ((1 - page).abs() * 2).clamp(0, 1))!;
        AvesApp.screenBrightness?.setApplicationScreenBrightness(value);
      });
    }

    _isVerticallyScrollingNotifier.value = true;
    _stopScrollMonitoringTimer();
    _verticalScrollMonitoringTimer = Timer(ADurations.infoScrollMonitoringTimerDelay, () {
      _isVerticallyScrollingNotifier.value = false;
    });
  }

  void _updateInfoPageInView() {
    _infoPageInViewNotifier.value = (verticalPager.page! - 1).clamp(0, 1);
  }

  void _stopScrollMonitoringTimer() {
    _verticalScrollMonitoringTimer?.cancel();
  }

  // when the entry changed (e.g. by scrolling through the PageView, or if the entry got deleted)
  Future<void> _onEntryChanged() async {
    final oldEntry = _oldEntry;
    final newEntry = entry;
    _oldEntry = entry;

    oldEntry?.visualChangeNotifier.removeListener(_onVisualChanged);

    if (newEntry != null) {
      final visualChangeNotifier = newEntry.visualChangeNotifier;
      if (!visualChangeNotifier.isDisposed) {
        visualChangeNotifier.addListener(_onVisualChanged);
      } else {
        await reportService.recordError(
          'Failed to register visual change listener on new entry because its notifier is already disposed'
          ', changing from old entry=$oldEntry to new entry=$newEntry',
        );
      }
      // make sure to locate the entry,
      // so that we can display the address instead of coordinates
      // even when initial collection locating has not reached this entry yet
      await newEntry.catalog(background: false, force: false, persistSourceFields: false);
      await newEntry.locate(
        background: false,
        force: false,
        geocoderLocale: settings.avesLocale,
      );
    } else {
      Navigator.maybeOf(context)?.pop();
    }

    if (!mounted) return;
    // needed to refresh when entry changes but the page does not (e.g. on page deletion)
    setState(() {});
  }

  // when the entry image itself changed (e.g. after rotation)
  void _onVisualChanged() async {
    if (!mounted) return;
    // rebuild to refresh the `Image` inside `ImagePage`
    setState(() {});
  }

  void _onPlayPauseIntent(PlayPauseIntent intent) {
    // address `TV-PP` requirement from https://developer.android.com/docs/quality-guidelines/tv-app-quality
    final _entry = entry;
    if (_entry != null && _entry.isVideo) {
      final controller = context.read<VideoConductor>().getController(_entry);
      if (controller != null) {
        bool toggle;
        switch (intent.type) {
          case .play:
            toggle = !controller.isPlaying;
          case .pause:
            toggle = controller.isPlaying;
          case .toggle:
            toggle = true;
        }
        if (toggle) {
          VideoActionNotification(
            controller: controller,
            entry: _entry,
            action: EntryAction.videoTogglePlay,
          ).dispatch(context);
        }
      }
    }
  }
}
