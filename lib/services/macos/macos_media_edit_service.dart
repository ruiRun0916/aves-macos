import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/entry/extensions/keys.dart';
import 'package:aves/services/common/image_op_events.dart';
import 'package:aves/services/macos/macos_folder_manager.dart';
import 'package:aves/services/macos/macos_image_header.dart';
import 'package:aves/services/macos/macos_metadata_service.dart';
import 'package:aves/services/media/enums.dart';
import 'package:aves/services/media/media_edit_service.dart';
import 'package:path/path.dart' as p;

class MacosMediaEditService implements MediaEditService {
  final Set<String> _cancelledOps = {};

  @override
  String get newOpId => DateTime.now().millisecondsSinceEpoch.toString();

  @override
  Future<void> cancelFileOp(String opId) async {
    _cancelledOps.add(opId);
  }

  @override
  Stream<ImageOpEvent> delete({
    String? opId,
    required Iterable<AvesEntry> entries,
  }) async* {
    MacosFolderManager.instance.suppressWatcherBriefly();
    for (final entry in entries) {
      if (opId != null && _cancelledOps.contains(opId)) break;
      final path = entry.path ?? macosUriToPath(entry.uri);
      var success = false;
      try {
        // Move to macOS Trash via Finder/osascript if possible, else delete file
        final file = File(path);
        if (file.existsSync()) {
          final trashDir = p.join(Platform.environment['HOME'] ?? '', '.Trash');
          if (Directory(trashDir).existsSync()) {
            final target = _uniquePath(p.join(trashDir, p.basename(path)));
            await file.rename(target);
          } else {
            await file.delete();
          }
          success = true;
        }
      } catch (_) {
        success = false;
      }
      yield ImageOpEvent(success: success, skipped: false, uri: entry.uri);
    }
    if (opId != null) _cancelledOps.remove(opId);
  }

  @override
  Stream<MoveOpEvent> move({
    String? opId,
    required Map<String, Iterable<AvesEntry>> entriesByDestination,
    required bool copy,
    required NameConflictStrategy nameConflictStrategy,
  }) async* {
    MacosFolderManager.instance.suppressWatcherBriefly();
    for (final mapEntry in entriesByDestination.entries) {
      final destDir = mapEntry.key;
      await Directory(destDir).create(recursive: true);

      for (final entry in mapEntry.value) {
        if (opId != null && _cancelledOps.contains(opId)) break;
        final srcPath = entry.path ?? macosUriToPath(entry.uri);
        final srcFile = File(srcPath);
        if (!srcFile.existsSync()) {
          yield MoveOpEvent(success: false, skipped: false, uri: entry.uri, newFields: const {}, deleted: false);
          continue;
        }

        var destPath = p.join(destDir, p.basename(srcPath));
        if (destPath == srcPath) {
          yield MoveOpEvent(success: true, skipped: true, uri: entry.uri, newFields: const {}, deleted: false);
          continue;
        }

        if (File(destPath).existsSync()) {
          switch (nameConflictStrategy) {
            case NameConflictStrategy.skip:
              yield MoveOpEvent(success: true, skipped: true, uri: entry.uri, newFields: const {}, deleted: false);
              continue;
            case NameConflictStrategy.rename:
              destPath = _uniquePath(destPath);
            case NameConflictStrategy.replace:
              await File(destPath).delete();
          }
        }

        try {
          if (copy) {
            await srcFile.copy(destPath);
          } else {
            try {
              await srcFile.rename(destPath);
            } catch (_) {
              await srcFile.copy(destPath);
              await srcFile.delete();
            }
            MacosMetadataStore.instance.migratePath(srcPath, destPath);
          }
          final stat = await File(destPath).stat();
          yield MoveOpEvent(
            success: true,
            skipped: false,
            uri: entry.uri,
            newFields: {
              EntryFields.uri: Uri.file(destPath).toString(),
              EntryFields.path: destPath,
              EntryFields.contentId: macosContentIdForPath(destPath),
              EntryFields.title: p.basenameWithoutExtension(destPath),
              EntryFields.dateModifiedMillis: stat.modified.millisecondsSinceEpoch,
            },
            deleted: false,
          );
        } catch (_) {
          yield MoveOpEvent(success: false, skipped: false, uri: entry.uri, newFields: const {}, deleted: false);
        }
      }
    }
    if (opId != null) _cancelledOps.remove(opId);
  }

  @override
  Stream<ExportOpEvent> export(
    Iterable<AvesEntry> entries, {
    required EntryConvertOptions options,
    required String destinationAlbum,
    required NameConflictStrategy nameConflictStrategy,
  }) async* {
    for (final entry in entries) {
      yield ExportOpEvent(success: false, skipped: true, uri: entry.uri, newFields: const {});
    }
  }

  @override
  Stream<MoveOpEvent> rename({
    String? opId,
    required Map<AvesEntry, String> entriesToNewName,
  }) async* {
    MacosFolderManager.instance.suppressWatcherBriefly();
    for (final pair in entriesToNewName.entries) {
      if (opId != null && _cancelledOps.contains(opId)) break;
      final entry = pair.key;
      final newName = pair.value;
      final srcPath = entry.path ?? macosUriToPath(entry.uri);
      final destPath = p.join(p.dirname(srcPath), newName);
      try {
        await File(srcPath).rename(destPath);
        MacosMetadataStore.instance.migratePath(srcPath, destPath);
        final stat = await File(destPath).stat();
        yield MoveOpEvent(
          success: true,
          skipped: false,
          uri: entry.uri,
          newFields: {
            EntryFields.uri: Uri.file(destPath).toString(),
            EntryFields.path: destPath,
            EntryFields.contentId: macosContentIdForPath(destPath),
            EntryFields.title: p.basenameWithoutExtension(destPath),
            EntryFields.dateModifiedMillis: stat.modified.millisecondsSinceEpoch,
          },
          deleted: false,
        );
      } catch (_) {
        yield MoveOpEvent(success: false, skipped: false, uri: entry.uri, newFields: const {}, deleted: false);
      }
    }
    if (opId != null) _cancelledOps.remove(opId);
  }

  @override
  Future<Map<String, Object?>> captureFrame(
    AvesEntry entry, {
    required String desiredName,
    required Map<String, Object?> exif,
    required Uint8List bytes,
    required String destinationAlbum,
    required NameConflictStrategy nameConflictStrategy,
  }) async {
    try {
      await Directory(destinationAlbum).create(recursive: true);
      final destPath = _uniquePath(p.join(destinationAlbum, '$desiredName.png'));
      await File(destPath).writeAsBytes(bytes, flush: true);
      return {
        EntryFields.uri: Uri.file(destPath).toString(),
        EntryFields.path: destPath,
        EntryFields.contentId: macosContentIdForPath(destPath),
      };
    } catch (_) {
      return {};
    }
  }

  String _uniquePath(String desired) {
    if (!File(desired).existsSync()) return desired;
    final dir = p.dirname(desired);
    final stem = p.basenameWithoutExtension(desired);
    final ext = p.extension(desired);
    var counter = 1;
    var candidate = p.join(dir, '${stem}_$counter$ext');
    while (File(candidate).existsSync()) {
      counter++;
      candidate = p.join(dir, '${stem}_$counter$ext');
    }
    return candidate;
  }
}
