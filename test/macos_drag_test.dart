import 'dart:io';

import 'package:aves/model/entry/entry.dart';
import 'package:aves/widgets/desktop/macos_drag_controller.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('mouse drag lifts photo card, highlights album, and drops file', (tester) async {
    final controller = MacosDesktopDragController.instance;
    final targetKey = GlobalKey();
    final tileKey = GlobalKey();
    List<AvesEntry>? received;
    bool? receivedCopy;

    // Use a real temporary PNG file so Image.file can decode without error
    final tempFile = File('${Directory.systemTemp.path}/aves_drag_unit_test.png');
    // 1x1 transparent PNG
    final pngBytes = [
      0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d, 0x49, 0x48, 0x44, 0x52,
      0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1f, 0x15, 0xc4,
      0x89, 0x00, 0x00, 0x00, 0x0a, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9c, 0x63, 0x00, 0x01, 0x00, 0x00,
      0x05, 0x00, 0x01, 0x0d, 0x0a, 0x2d, 0xb4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4e, 0x44, 0xae,
      0x42, 0x60, 0x82,
    ];
    tempFile.writeAsBytesSync(pngBytes);

final testEntry = AvesEntry(id: 12345, uri: Uri.file(tempFile.path).toString(), path: tempFile.path, contentId: 12345, pageId: null, mimeType: 'image/png', width: 1, height: 1, rotationDegrees: 0, sizeBytes: 100, sourceTitle: 'test.png', dateAddedSecs: 0, dateModifiedMillis: 0, sourceDateTakenMillis: null, durationMillis: null, trashed: false, origin: 0);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              Positioned(
                left: 20,
                top: 100,
                width: 180,
                height: 30,
                child: Container(key: targetKey, color: Colors.blueGrey, child: const Text('AlbumTarget')),
              ),
              Positioned(
                left: 300,
                top: 200,
                width: 150,
                height: 150,
                child: Listener(
                  key: tileKey,
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (d) {
                    if (d.kind == PointerDeviceKind.mouse && d.buttons == kPrimaryButton) {
                      controller.armDrag([testEntry], d.position);
                    }
                  },
                  child: Container(color: Colors.pink, child: const Text('SourceTile')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    controller.registerDropTarget(
      code: 'album:test',
      key: targetKey,
      onDrop: (entries, copy) async {
        received = entries;
        receivedCopy = copy;
      },
    );

    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    const start = Offset(350, 250);
    await gesture.moveTo(start);
    await tester.pump();
    await gesture.down(start);
    await tester.pump();

    // 1. Small 3px move -> should NOT start drag yet
    await gesture.moveTo(const Offset(353, 250));
    await tester.pump();
    expect(controller.isDragging, isFalse);

    // 2. Move 60px -> SHOULD start drag immediately
    await gesture.moveTo(const Offset(410, 270));
    await tester.pump();
    expect(controller.isDragging, isTrue);

    // 3. Move over the album drop target (center 110, 115) -> should highlight album
    await gesture.moveTo(const Offset(110, 115));
    await tester.pump();
    expect(controller.isDragging, isTrue);
    expect(controller.isHovered('album:test'), isTrue);
    expect(tester.takeException(), isNull);

    // 4. Release mouse on the album -> should trigger onDrop with [testEntry]
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(controller.isDragging, isFalse);
    expect(received, isNotNull);
    expect(received!.length, 1);
    expect(received!.first.contentId, 12345);

    controller.unregisterDropTarget('album:test');
    if (tempFile.existsSync()) tempFile.deleteSync();
  });
}
