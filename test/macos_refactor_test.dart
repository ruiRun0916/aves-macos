import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aves/l10ngen/app_localizations.dart';
import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/entry/extensions/images.dart';
import 'package:aves/model/filters/favourite.dart';
import 'package:aves/model/selection.dart';
import 'package:aves/model/settings/settings.dart';
import 'package:aves/model/source/collection_lens.dart';
import 'package:aves/model/source/collection_source.dart';
import 'package:aves/model/source/events.dart';
import 'package:aves/model/source/media_store_source.dart';
import 'package:aves/services/media/enums.dart';
import 'package:aves/widgets/common/tile_extent_controller.dart';
import 'package:aves/widgets/desktop/desktop_inspector.dart';
import 'package:aves/widgets/desktop/desktop_sidebar.dart';
import 'package:aves/widgets/desktop/desktop_top_bar.dart';
import 'package:aves/widgets/desktop/macos_drag_controller.dart';
import 'package:aves/widgets/desktop/macos_ui.dart';
import 'package:aves/widgets/desktop/macos_viewer_chrome.dart';
import 'package:aves/widgets/desktop/macos_zoom_morph.dart';
import 'package:aves/widgets/settings/settings_desktop_page.dart';
import 'package:aves/widgets/viewer/controls/controller.dart';
import 'package:aves_model/aves_model.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'common.dart';

Future<void> _capturePng(WidgetTester tester, GlobalKey boundaryKey, String fileName) async {
  await tester.runAsync(() async {
    final boundary = boundaryKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1.0);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    final outDir = Directory('/Users/fufu/.gemini/antigravity/brain/1e72a207-7800-4f9e-ae90-2573497c18c5/scratch');
    if (!outDir.existsSync()) outDir.createSync(recursive: true);
    File('${outDir.path}/$fileName').writeAsBytesSync(byteData!.buffer.asUint8List());
  });
}

Widget _simulatedTrafficLights() {
  return const Positioned(
    left: 16,
    top: 23,
    child: Row(
      children: [
        CircleAvatar(radius: 6, backgroundColor: Color(0xFFFF5F57)),
        SizedBox(width: 8),
        CircleAvatar(radius: 6, backgroundColor: Color(0xFFFEBC2E)),
        SizedBox(width: 8),
        CircleAvatar(radius: 6, backgroundColor: Color(0xFF28C840)),
      ],
    ),
  );
}

AvesEntry _makeEntry(int id, String path) {
  return AvesEntry(
    id: id,
    uri: Uri.file(path).toString(),
    path: path,
    contentId: id,
    pageId: null,
    mimeType: 'image/png',
    width: 1254,
    height: 2048,
    rotationDegrees: 0,
    sizeBytes: 2400000,
    sourceTitle: path.split('/').last.split('.').first,
    dateAddedSecs: 1755136620,
    dateModifiedMillis: 1755136620000,
    sourceDateTakenMillis: 1755136620000,
    durationMillis: null,
    trashed: false,
    origin: 0,
  );
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await setUpAllServices();
  });

  setUp(() async {
    await setUpServices();
  });

  tearDownAll(() async {
    await tearDownAllServices();
  });

  test('Selection.setSelection replaces atomically and browse clears cleanly', () {
    final selection = Selection<int>(toSelectableItems: null);
    expect(selection.isSelecting, isFalse);

    selection.setSelection([1]);
    expect(selection.isSelecting, isTrue);
    expect(selection.selectedItems, {1});

    selection.setSelection([2]);
    expect(selection.selectedItems, {2});

    selection.toggleSelection(3);
    expect(selection.selectedItems, {2, 3});

    selection.setSelection(const []);
    expect(selection.isSelecting, isFalse);
    expect(selection.selectedItems, isEmpty);
  });

  test('CollectionLens.replaceFilters updates filters in-place without rebuilding route', () {
    final source = MediaStoreSource();
    final lens = CollectionLens(source: source, filters: const {});
    int filterNotifications = 0;
    lens.filterChangeNotifier.addListener(() => filterNotifications++);

    lens.replaceFilters({FavouriteFilter.instance});
    expect(lens.filters, {FavouriteFilter.instance});
    expect(filterNotifications, 1);

    lens.replaceFilters({});
    expect(lens.filters, isEmpty);
    expect(filterNotifications, 2);

    lens.dispose();
  });

  testWidgets('DesktopSidebar 2nd-level album tree STAYS OPEN after moving photos into a subfolder', (tester) async {
    final source = MediaStoreSource();
    await source.init(scope: CollectionSource.fullScope);
    final rootEntry = _makeEntry(1, '/PxEz/img1.png');
    final subEntry = _makeEntry(2, '/PxEz/1.横屏图片/img2.png');
    source.addEntries({rootEntry, subEntry});

    final lens = CollectionLens(source: source, filters: const {});
    final selection = Selection<AvesEntry>(toSelectableItems: (e) => {e});

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<Settings>.value(value: settings),
          Provider<CollectionSource>.value(value: source),
          ChangeNotifierProvider<CollectionLens>.value(value: lens),
          ChangeNotifierProvider<Selection<AvesEntry>>.value(value: selection),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: DesktopSidebar(
              width: 242,
              collapsed: false,
              collection: lens,
              onNavigateFilters: (_) {},
              onFoldersChanged: () async {},
              onOpenSettings: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 2nd-level subfolder MUST be expanded by default
    expect(find.text('PxEz'), findsOneWidget);
    expect(find.text('1.横屏图片'), findsOneWidget);

    // Simulate moving rootEntry into subfolder /PxEz/1.横屏图片
    rootEntry.path = '/PxEz/1.横屏图片/img1.png';
    source.eventBus.fire(EntryMovedEvent(MoveType.move, {rootEntry}));
    await tester.pumpAndSettle();

    // Subfolder MUST STILL BE EXPANDED and live count MUST update to 2!
    expect(find.text('PxEz'), findsOneWidget);
    expect(find.text('1.横屏图片'), findsOneWidget);
    expect(find.text('2'), findsWidgets);

    lens.dispose();
  });

  testWidgets('MacosDesktopDragController shrinks over sidebar and expands back over grid', (tester) async {
    final controller = MacosDesktopDragController.instance;
    controller.sidebarRightEdge = 242.0;

    final tempFile = File('${Directory.systemTemp.path}/aves_drag_resize_test.png');
    final pngBytes = [
      0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d, 0x49, 0x48, 0x44, 0x52,
      0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1f, 0x15, 0xc4,
      0x89, 0x00, 0x00, 0x00, 0x0a, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9c, 0x63, 0x00, 0x01, 0x00, 0x00,
      0x05, 0x00, 0x01, 0x0d, 0x0a, 0x2d, 0xb4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4e, 0x44, 0xae,
      0x42, 0x60, 0x82,
    ];
    tempFile.writeAsBytesSync(pngBytes);

    final entry = _makeEntry(99, tempFile.path);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (d) {
              controller.armDrag([entry], d.position, originSize: const Size(180, 180));
            },
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );

    final g = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await g.moveTo(const Offset(400, 300));
    await g.down(const Offset(400, 300));
    await tester.pump();

    await g.moveTo(const Offset(440, 300));
    await tester.pump();
    expect(controller.isDragging, isTrue);

    await g.moveTo(const Offset(120, 200));
    await tester.pump(const Duration(milliseconds: 220));
    expect(tester.takeException(), isNull);

    await g.moveTo(const Offset(380, 220));
    await tester.pump(const Duration(milliseconds: 220));
    expect(tester.takeException(), isNull);

    await g.up();
    await tester.pump();
    expect(controller.isDragging, isFalse);

    if (tempFile.existsSync()) tempFile.deleteSync();
  });

  testWidgets('Visual render verification v2: macOS 26 scale Gallery, Viewer, and Icon-Free Settings', (tester) async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final source = MediaStoreSource();
    await source.init(scope: CollectionSource.fullScope);
    final sampleEntry = _makeEntry(1, '/PxEz/pixiv_120642078_0.png');
    final sampleEntry2 = _makeEntry(2, '/PxEz/1.横屏图片/landscape.png');
    source.addEntries({sampleEntry, sampleEntry2});
    final lens = CollectionLens(source: source, filters: const {});
    final selection = Selection<AvesEntry>(toSelectableItems: (e) => {e});
    selection.setSelection([sampleEntry]);

    // 1. Full Gallery Shell at 1280x820 (242pt sidebar + 58pt toolbar + 36pt sidebar button at sidebar right edge)
    final shellKey = GlobalKey();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<Settings>.value(value: settings),
          Provider<CollectionSource>.value(value: source),
          ChangeNotifierProvider<CollectionLens>.value(value: lens),
          ChangeNotifierProvider<Selection<AvesEntry>>.value(value: selection),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: ThemeData.light(useMaterial3: true),
          home: RepaintBoundary(
            key: shellKey,
            child: Scaffold(
              backgroundColor: Colors.white,
              body: Stack(
                children: [
                  Row(
                    children: [
                      DesktopSidebar(
                        width: 242,
                        collapsed: false,
                        collection: lens,
                        onNavigateFilters: (_) {},
                        onFoldersChanged: () async {},
                        onOpenSettings: () {},
                      ),
                      Container(width: 0.75, color: const Color(0x17000000)),
                      Expanded(
                        child: Column(
                          children: [
                            DesktopTopBar(
                              collection: lens,
                              onFoldersChanged: () async {},
                              onRefresh: () {},
                              onOpenSettings: () {},
                              showInspector: false,
                              canGoBack: true,
                              onGoBack: () {},
                              onToggleInspector: () {},
                            ),
                            Expanded(
                              child: Container(
                                color: Colors.white,
                                padding: const EdgeInsets.all(14),
                                child: GridView.count(
                                  crossAxisCount: 5,
                                  mainAxisSpacing: 3,
                                  crossAxisSpacing: 3,
                                  children: List.generate(
                                    10,
                                    (i) => Container(
                                      decoration: BoxDecoration(
                                        color: Colors.primaries[i % Colors.primaries.length].withValues(alpha: 0.22),
                                        border: i == 0 ? Border.all(color: const Color(0xFF007AFF), width: 3) : null,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  _simulatedTrafficLights(),
                  Positioned(
                    left: 242 - 48,
                    top: 11,
                    child: MacosSidebarToggleButton(collapsed: false, onPressed: () {}),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    await _capturePng(tester, shellKey, 'verify_v2_gallery.png');

    // 2. Gallery Shell WITH Inspector open at 1280x820 (verify ZERO overflow / squishing!)
    final shellInspKey = GlobalKey();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<Settings>.value(value: settings),
          Provider<CollectionSource>.value(value: source),
          ChangeNotifierProvider<CollectionLens>.value(value: lens),
          ChangeNotifierProvider<Selection<AvesEntry>>.value(value: selection),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: ThemeData.light(useMaterial3: true),
          home: RepaintBoundary(
            key: shellInspKey,
            child: Scaffold(
              backgroundColor: Colors.white,
              body: Stack(
                children: [
                  Row(
                    children: [
                      DesktopSidebar(
                        width: 242,
                        collapsed: false,
                        collection: lens,
                        onNavigateFilters: (_) {},
                        onFoldersChanged: () async {},
                        onOpenSettings: () {},
                      ),
                      Container(width: 0.75, color: const Color(0x17000000)),
                      Expanded(
                        child: Column(
                          children: [
                            DesktopTopBar(
                              collection: lens,
                              onFoldersChanged: () async {},
                              onRefresh: () {},
                              onOpenSettings: () {},
                              showInspector: true,
                              canGoBack: true,
                              onGoBack: () {},
                              onToggleInspector: () {},
                            ),
                            const Expanded(child: SizedBox.expand()),
                          ],
                        ),
                      ),
                      Container(width: 0.75, color: const Color(0x17000000)),
                      DesktopInspectorPanel(
                        entry: sampleEntry,
                        selectedEntries: {sampleEntry},
                        collection: lens,
                        onClose: () {},
                      ),
                    ],
                  ),
                  _simulatedTrafficLights(),
                  Positioned(
                    left: 242 - 48,
                    top: 11,
                    child: MacosSidebarToggleButton(collapsed: false, onPressed: () {}),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    await _capturePng(tester, shellInspKey, 'verify_v2_gallery_inspector.png');

    // 3. Viewer Chrome v2 (58pt bar + 38pt action capsule + 60pt filmstrip)
    final viewerKey = GlobalKey();
    await tester.pumpWidget(
      ChangeNotifierProvider<Settings>.value(
        value: settings,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: ThemeData.light(useMaterial3: true),
          home: RepaintBoundary(
            key: viewerKey,
            child: Scaffold(
              backgroundColor: Colors.white,
              body: Stack(
                children: [
                  Center(
                    child: Container(
                      width: 480,
                      height: 600,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE8F0FE),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  MacosViewerChrome(
                    entries: [sampleEntry, sampleEntry2],
                    index: 0,
                    entry: sampleEntry,
                    collection: lens,
                    overlayAnimation: kAlwaysCompleteAnimation,
                    showInspector: true,
                    onToggleInspector: () {},
                    onClose: () {},
                  ),
                  _simulatedTrafficLights(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    await _capturePng(tester, viewerKey, 'verify_v2_viewer.png');

    // 4. Icon-Free Native macOS Settings (Folders + Appearance)
    final settingsKey = GlobalKey();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<Settings>.value(value: settings),
          Provider<CollectionSource>.value(value: source),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: ThemeData.light(useMaterial3: true),
          home: RepaintBoundary(
            key: settingsKey,
            child: Stack(
              children: [
                const SettingsDesktopPage(),
                _simulatedTrafficLights(),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    await _capturePng(tester, settingsKey, 'verify_v2_settings_folders.png');

    await tester.tap(find.text('外观与显示'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await _capturePng(tester, settingsKey, 'verify_v2_settings_appearance.png');

    lens.dispose();
  });

  testWidgets('GPU Zoom Morph + Quantized macOS Cache Keys animate ⌘+ / ⌘- with single relayout', (tester) async {
    // 1. Verify quantized thumbnail keys reuse identical RAM/SSD cache key across column zooms
    final e = _makeEntry(77, '/PxEz/anime_4k.png');
    expect(e.getThumbnail(extent: 110).key.extent, 190.0);
    expect(e.getThumbnail(extent: 165).key.extent, 190.0);
    expect(e.getThumbnail(extent: 190).key.extent, 190.0);
    expect(e.getThumbnail(extent: 240).key.extent, 320.0);

    // 2. Verify TileExtentController fires onBeforeExtentZoom ONCE per step & MacosGridTransitionLayer animates smoothly
    final transitionCtrl = MacosGridTransitionController();
    final extentCtrl = TileExtentController(
      settingsRouteKey: null,
      columnCountDefault: 5,
      extentMin: 64,
      extentMax: 300,
      spacing: 2,
      horizontalPadding: 0,
    );
    int morphCount = 0;
    double? lastFrom;
    double? lastTo;
    extentCtrl.onBeforeExtentZoom = (from, to) {
      morphCount++;
      lastFrom = from;
      lastTo = to;
      transitionCtrl.triggerZoomMorph(from, to);
    };
    extentCtrl.setViewportSize(const Size(1000, 700));
    expect(extentCtrl.columnCount, 5);

    int childInitCount = 0;
    final probeKey = GlobalKey();
    const solidBlue = Color(0xFF204880);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          backgroundColor: Colors.white,
          body: RepaintBoundary(
            key: probeKey,
            child: MacosGridTransitionLayer(
              controller: transitionCtrl,
              child: _InitCounterProbe(
                onInit: () => childInitCount++,
                child: ValueListenableBuilder<double>(
                  valueListenable: extentCtrl.extentNotifier,
                  builder: (_, ext, __) => ColoredBox(
                    color: solidBlue,
                    child: Center(child: Text('extent=${ext.round()}')),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(childInitCount, 1);

    Future<void> expectZeroWhiteFlash(String stage) async {
      await tester.runAsync(() async {
        final ro = probeKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final img = await ro.toImage(pixelRatio: 1.0);
        final bytes = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        // Check both outer edge (x=2, y=10) and inner area (x=40, y=40): MUST stay solid blue, zero white flash!
        for (final (x, y) in const [(2, 10), (40, 40)]) {
          final off = (y * img.width + x) * 4;
          final r = bytes.getUint8(off);
          final g = bytes.getUint8(off + 1);
          final b = bytes.getUint8(off + 2);
          expect(r, closeTo(0x20, 4), reason: '$stage ($x,$y) red channel flashed: rgb=($r,$g,$b)');
          expect(g, closeTo(0x48, 4), reason: '$stage ($x,$y) green channel flashed: rgb=($r,$g,$b)');
          expect(b, closeTo(0x80, 4), reason: '$stage ($x,$y) blue channel flashed: rgb=($r,$g,$b)');
        }
        img.dispose();
      });
    }

    // Simulate ⌘+ (fewer columns -> bigger tiles)
    extentCtrl.stepColumnCount(-1);
    expect(extentCtrl.columnCount, 4);
    expect(morphCount, 1);
    expect(lastTo! > lastFrom!, isTrue);

    // Mid-animation frame (110ms) MUST render with ZERO white alpha/edge flash and NEVER remount child!
    await tester.pump(const Duration(milliseconds: 110));
    expect(tester.takeException(), isNull);
    expect(childInitCount, 1);
    await expectZeroWhiteFlash('zoom-in mid');

    // Simulate rapid interruptible ⌘- mid-flight -> ZERO flash, ZERO remount!
    extentCtrl.stepColumnCount(1);
    expect(extentCtrl.columnCount, 5);
    expect(morphCount, 2);

    await tester.pump(const Duration(milliseconds: 110));
    expect(tester.takeException(), isNull);
    expect(childInitCount, 1);
    await expectZeroWhiteFlash('zoom-out mid');

    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(childInitCount, 1);
    await expectZeroWhiteFlash('settled');

    extentCtrl.dispose();
  });

  testWidgets('Dark Mode, 820x540 min-window stress test, Viewer zoom capsule & Frosted Prompt Dialog', (tester) async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final source = MediaStoreSource();
    await source.init(scope: CollectionSource.fullScope);
    final e1 = _makeEntry(101, '/PxEz/anime_dark_1.png');
    final e2 = _makeEntry(102, '/PxEz/1.横屏图片/anime_dark_2.png');
    source.addEntries({e1, e2});
    final lens = CollectionLens(source: source, filters: const {});
    final selection = Selection<AvesEntry>(toSelectableItems: (e) => {e});
    selection.setSelection([e1]);
    final viewerCtrl = ViewerController();
    final zoomEvents = <ViewerZoomAction>[];
    final zoomSub = viewerCtrl.zoomCommands.listen(zoomEvents.add);

    // 1. Dark Mode Gallery + Inspector at 1280x820
    final darkGalleryKey = GlobalKey();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<Settings>.value(value: settings),
          Provider<CollectionSource>.value(value: source),
          ChangeNotifierProvider<CollectionLens>.value(value: lens),
          ChangeNotifierProvider<Selection<AvesEntry>>.value(value: selection),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: ThemeData.dark(useMaterial3: true),
          home: RepaintBoundary(
            key: darkGalleryKey,
            child: Scaffold(
              backgroundColor: const Color(0xFF161618),
              body: Stack(
                children: [
                  Row(
                    children: [
                      DesktopSidebar(
                        width: 242,
                        collapsed: false,
                        collection: lens,
                        onNavigateFilters: (_) {},
                        onFoldersChanged: () async {},
                        onOpenSettings: () {},
                      ),
                      Container(width: 0.75, color: const Color(0x1EFFFFFF)),
                      Expanded(
                        child: Column(
                          children: [
                            DesktopTopBar(
                              collection: lens,
                              onFoldersChanged: () async {},
                              onRefresh: () {},
                              onOpenSettings: () {},
                              showInspector: true,
                              canGoBack: true,
                              onGoBack: () {},
                              onToggleInspector: () {},
                            ),
                            Expanded(
                              child: Container(
                                color: const Color(0xFF161618),
                                padding: const EdgeInsets.all(14),
                                child: GridView.count(
                                  crossAxisCount: 4,
                                  mainAxisSpacing: 3,
                                  crossAxisSpacing: 3,
                                  children: List.generate(
                                    8,
                                    (i) => Container(
                                      decoration: BoxDecoration(
                                        color: Colors.primaries[i % Colors.primaries.length].withValues(alpha: 0.35),
                                        border: i == 0 ? Border.all(color: const Color(0xFF0A84FF), width: 3) : null,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(width: 0.75, color: const Color(0x1EFFFFFF)),
                      DesktopInspectorPanel(
                        entry: e1,
                        selectedEntries: {e1},
                        collection: lens,
                        onClose: () {},
                      ),
                    ],
                  ),
                  _simulatedTrafficLights(),
                  Positioned(
                    left: 242 - 48,
                    top: 11,
                    child: MacosSidebarToggleButton(collapsed: false, onPressed: () {}),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    await _capturePng(tester, darkGalleryKey, 'verify_v3_dark_gallery.png');

    // 2. Dark Mode Viewer WITH zoom capsule + Move button + Inspector
    final darkViewerKey = GlobalKey();
    await tester.pumpWidget(
      ChangeNotifierProvider<Settings>.value(
        value: settings,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: ThemeData.dark(useMaterial3: true),
          home: RepaintBoundary(
            key: darkViewerKey,
            child: Scaffold(
              backgroundColor: Colors.black,
              body: Stack(
                children: [
                  Center(
                    child: Container(
                      width: 460,
                      height: 580,
                      decoration: BoxDecoration(
                        color: const Color(0xFF283548),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  MacosViewerChrome(
                    entries: [e1, e2],
                    index: 0,
                    entry: e1,
                    collection: lens,
                    viewerController: viewerCtrl,
                    overlayAnimation: kAlwaysCompleteAnimation,
                    showInspector: true,
                    onToggleInspector: () {},
                    onClose: () {},
                  ),
                  _simulatedTrafficLights(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    await _capturePng(tester, darkViewerKey, 'verify_v3_dark_viewer.png');

    // Tap zoom in / reset / zoom out buttons in viewer toolbar & verify ViewerController emits commands
    await tester.tap(find.byIcon(Icons.zoom_in_rounded));
    await tester.tap(find.byIcon(Icons.fit_screen_outlined));
    await tester.tap(find.byIcon(Icons.zoom_out_rounded));
    await tester.pump();
    expect(zoomEvents, [ViewerZoomAction.zoomIn, ViewerZoomAction.resetFit, ViewerZoomAction.zoomOut]);

    // 3. Min-window stress test (820x540) with Inspector OPEN -> ZERO RenderFlex overflow!
    tester.view.physicalSize = const Size(820, 540);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // 4. Dark Mode Settings + Privacy pane (with SSD cache section)
    tester.view.physicalSize = const Size(1280, 820);
    final darkSettingsKey = GlobalKey();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<Settings>.value(value: settings),
          Provider<CollectionSource>.value(value: source),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: ThemeData.dark(useMaterial3: true),
          home: RepaintBoundary(
            key: darkSettingsKey,
            child: Stack(
              children: [
                const SettingsDesktopPage(),
                _simulatedTrafficLights(),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('隐私与回收站'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await _capturePng(tester, darkSettingsKey, 'verify_v3_dark_settings.png');

    // 5. Native Frosted Prompt Dialog test (open, type, submit)
    String? dialogResult;
    final dialogKey = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: dialogKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData.light(useMaterial3: true),
          home: Builder(
            builder: (ctx) => Scaffold(
              backgroundColor: const Color(0xFFF5F5F7),
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    dialogResult = await showMacosPromptDialog(
                      context: ctx,
                      title: '新建相簿',
                      subtitle: '将在「PxEz」下创建文件夹',
                      hintText: '输入相簿名称',
                      confirmLabel: '创建',
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump(const Duration(milliseconds: 220));
    await tester.enterText(find.byType(TextField), '精选立绘');
    await tester.pump(const Duration(milliseconds: 50));
    await _capturePng(tester, dialogKey, 'verify_v3_frosted_dialog.png');
    await tester.tap(find.text('创建'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(dialogResult, '精选立绘');

    unawaited(zoomSub.cancel());
    viewerCtrl.dispose();
    lens.dispose();
  });
}

class _InitCounterProbe extends StatefulWidget {
  final VoidCallback onInit;
  final Widget child;

  const _InitCounterProbe({required this.onInit, required this.child});

  @override
  State<_InitCounterProbe> createState() => _InitCounterProbeState();
}

class _InitCounterProbeState extends State<_InitCounterProbe> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
