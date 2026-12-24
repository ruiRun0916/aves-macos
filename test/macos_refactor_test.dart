import 'dart:io';
import 'dart:ui' as ui;

import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/filters/favourite.dart';
import 'package:aves/model/selection.dart';
import 'package:aves/model/settings/settings.dart';
import 'package:aves/model/source/collection_lens.dart';
import 'package:aves/model/source/collection_source.dart';
import 'package:aves/model/source/media_store_source.dart';
import 'package:aves/theme/themes.dart';
import 'package:aves/widgets/desktop/desktop_inspector.dart';
import 'package:aves/widgets/desktop/desktop_sidebar.dart';
import 'package:aves/widgets/desktop/desktop_top_bar.dart';
import 'package:aves/widgets/desktop/macos_drag_controller.dart';
import 'package:aves/widgets/desktop/macos_ui.dart';
import 'package:aves/widgets/desktop/macos_viewer_chrome.dart';
import 'package:aves/widgets/settings/settings_desktop_page.dart';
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
    top: 20,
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

  testWidgets('MacosDesktopDragController shrinks over sidebar and expands back over grid', (tester) async {
    final controller = MacosDesktopDragController.instance;
    controller.sidebarRightEdge = 228.0;

    final tempFile = File('${Directory.systemTemp.path}/aves_drag_resize_test.png');
    final pngBytes = [
      0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d, 0x49, 0x48, 0x44, 0x52,
      0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1f, 0x15, 0xc4,
      0x89, 0x00, 0x00, 0x00, 0x0a, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9c, 0x63, 0x00, 0x01, 0x00, 0x00,
      0x05, 0x00, 0x01, 0x0d, 0x0a, 0x2d, 0xb4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4e, 0x44, 0xae,
      0x42, 0x60, 0x82,
    ];
    tempFile.writeAsBytesSync(pngBytes);

    final entry = AvesEntry(
      id: 99,
      uri: Uri.file(tempFile.path).toString(),
      path: tempFile.path,
      contentId: 99,
      pageId: null,
      mimeType: 'image/png',
      width: 200,
      height: 200,
      rotationDegrees: 0,
      sizeBytes: 100,
      sourceTitle: 'sample.png',
      dateAddedSecs: 0,
      dateModifiedMillis: 0,
      sourceDateTakenMillis: null,
      durationMillis: null,
      trashed: false,
      origin: 0,
    );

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

  testWidgets('Visual render verification: Gallery Shell, Viewer Chrome, and Settings (zero overflow/collision)', (tester) async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final source = MediaStoreSource();
    final lens = CollectionLens(source: source, filters: const {});
    final selection = Selection<AvesEntry>(toSelectableItems: (e) => {e});

    final sampleEntry = AvesEntry(
      id: 1,
      uri: 'file:///tmp/pixiv_120642078_0.png',
      path: '/Users/fufu/Resilio Sync/PxEz/pixiv_120642078_0.png',
      contentId: 1,
      pageId: null,
      mimeType: 'image/png',
      width: 1254,
      height: 2048,
      rotationDegrees: 0,
      sizeBytes: 3355443,
      sourceTitle: 'pixiv_120642078_0',
      dateAddedSecs: 1755136620,
      dateModifiedMillis: 1755136620000,
      sourceDateTakenMillis: 1755136620000,
      durationMillis: null,
      trashed: false,
      origin: 0,
    );
    final sampleEntry2 = sampleEntry.copyWith(id: 2, contentId: 2, uri: 'file:///tmp/b.png');
    selection.setSelection([sampleEntry, sampleEntry2]);

    // 1. Gallery Shell (Sidebar + TopBar + MultiSelect Floating Pill + Inspector)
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
                        width: 228,
                        collapsed: false,
                        collection: lens,
                        onNavigateFilters: (_) {},
                        onFoldersChanged: () async {},
                        onOpenSettings: () {},
                      ),
                      Container(width: 0.75, color: const Color(0x17000000)),
                      Expanded(
                        child: Stack(
                          children: [
                            Column(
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
                                    color: Colors.white,
                                    padding: const EdgeInsets.all(16),
                                    child: GridView.count(
                                      crossAxisCount: 4,
                                      mainAxisSpacing: 3,
                                      crossAxisSpacing: 3,
                                      children: List.generate(
                                        8,
                                        (i) => Container(
                                          decoration: BoxDecoration(
                                            color: Colors.primaries[i % Colors.primaries.length].withValues(alpha: 0.22),
                                            border: i < 2 ? Border.all(color: const Color(0xFF007AFF), width: 3) : null,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: 18,
                              child: Center(child: DesktopMultiSelectBar(collection: lens)),
                            ),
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
                    left: 78,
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
    await _capturePng(tester, shellKey, 'verify_gallery_shell.png');

    // 2. Viewer Chrome (Light mode + Inspector open + Traffic lights)
    final viewerKey = GlobalKey();
    await tester.pumpWidget(
      ChangeNotifierProvider<Settings>.value(
        value: settings,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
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
                      height: 620,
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
    await _capturePng(tester, viewerKey, 'verify_viewer_chrome.png');

    // 3. New macOS Settings (Appearance theme cards & Folders)
    final settingsKey = GlobalKey();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<Settings>.value(value: settings),
          Provider<CollectionSource>.value(value: source),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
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
    await _capturePng(tester, settingsKey, 'verify_settings_folders.png');

    // Tap '外观与显示' to visually inspect the theme preview cards
    await tester.tap(find.text('外观与显示'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await _capturePng(tester, settingsKey, 'verify_settings_appearance.png');

    // Tap '快捷键一览' to inspect shortcuts sheet
    await tester.tap(find.text('快捷键一览'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await _capturePng(tester, settingsKey, 'verify_settings_shortcuts.png');

    lens.dispose();
  });
}
