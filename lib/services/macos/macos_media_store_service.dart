import 'dart:async';
import 'dart:io';

import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/entry/extensions/keys.dart';
import 'package:aves/model/entry/origins.dart';
import 'package:aves/services/macos/macos_folder_manager.dart';
import 'package:aves/services/macos/macos_image_header.dart';
import 'package:aves/services/media/media_store_service.dart';
import 'package:path/path.dart' as p;

class MacosMediaStoreService implements MediaStoreService {
  @override
  Future<List<int>> checkObsoleteContentIds(List<int?> knownContentIds) async => [];

  @override
  Future<List<int>> checkObsoletePaths(Map<int?, String?> knownPathById) async {
    await MacosFolderManager.instance.init();
    final allowedRoots = MacosFolderManager.instance.folders;
    final obsolete = <int>[];

    knownPathById.forEach((id, path) {
      if (id == null) return;
      if (path == null || !File(path).existsSync()) {
        obsolete.add(id);
        return;
      }
      // Also prune any previously cached entry outside the user's currently selected folders!
      final insideAllowed = allowedRoots.any((root) => path == root || path.startsWith('$root/'));
      if (!insideAllowed) {
        obsolete.add(id);
      }
    });
    return obsolete;
  }

  @override
  Future<List<String>> getChangedUris(Map<String, int?> sinceGenerationByVolume) async => [];

  @override
  Future<Map<String, int>?> getGenerationByVolume() async => null;

  @override
  Stream<AvesEntry> getEntries(Map<int?, int?> knownEntries, {String? directory}) async* {
    await MacosFolderManager.instance.init();
    final roots = directory != null ? [directory] : MacosFolderManager.instance.folders;
    if (roots.isEmpty) return;

    final visited = <String>{};
    final batch = <(File, String)>[];
    const batchSize = 32;

    Future<List<AvesEntry>> processBatch(List<(File, String)> items) async {
      final results = await Future.wait(items.map((item) async {
        final (file, mimeType) = item;
        final filePath = file.path;
        FileStat stat;
        try {
          stat = await file.stat();
        } catch (_) {
          return null;
        }
        if (stat.type != FileSystemEntityType.file) return null;

        final contentId = macosContentIdForPath(filePath);
        final modifiedMillis = stat.modified.millisecondsSinceEpoch;
        if (knownEntries[contentId] == modifiedMillis) return null;

        final header = mimeType.startsWith('image/') ? MacosImageHeader.readSync(filePath) : null;
        final fields = <String, Object?>{
          EntryFields.uri: Uri.file(filePath).toString(),
          EntryFields.path: filePath,
          EntryFields.contentId: contentId,
          EntryFields.mimeType: mimeType,
          EntryFields.width: header?.width ?? 0,
          EntryFields.height: header?.height ?? 0,
          EntryFields.rotationDegrees: 0,
          EntryFields.sizeBytes: stat.size,
          EntryFields.title: p.basenameWithoutExtension(filePath),
          EntryFields.dateAddedSecs: stat.changed.millisecondsSinceEpoch ~/ 1000,
          EntryFields.dateModifiedMillis: modifiedMillis,
          EntryFields.sourceDateTakenMillis: modifiedMillis,
          EntryFields.durationMillis: null,
          EntryFields.trashed: 0,
          EntryFields.origin: EntryOrigins.mediaStoreContent,
        };
        AvesEntry.normalizeMimeTypeFields(fields);
        return AvesEntry.fromMap(fields);
      }));
      return results.nonNulls.toList(growable: false);
    }

    for (final rootPath in roots) {
      final rootDir = Directory(rootPath);
      if (!rootDir.existsSync()) continue;

      Stream<FileSystemEntity> entities;
      try {
        entities = rootDir.list(recursive: true, followLinks: false);
      } catch (_) {
        continue;
      }

      await for (final entity in entities.handleError((_) {})) {
        if (entity is! File) continue;
        final filePath = entity.path;

        final segments = p.split(filePath);
        if (segments.any((s) => s.startsWith('.') || s.endsWith('.photoslibrary') || s.endsWith('.app') || s == 'node_modules')) {
          continue;
        }
        if (!visited.add(filePath)) continue;

        final mimeType = macosMimeTypeForPath(filePath);
        if (mimeType == null) continue;

        batch.add((entity, mimeType));
        if (batch.length >= batchSize) {
          final entries = await processBatch(List.of(batch));
          batch.clear();
          for (final entry in entries) {
            yield entry;
          }
        }
      }
    }

    if (batch.isNotEmpty) {
      final entries = await processBatch(batch);
      for (final entry in entries) {
        yield entry;
      }
    }
  }

  @override
  Future<Uri?> scanFile(String path, String mimeType) async {
    if (File(path).existsSync()) {
      return Uri.file(path);
    }
    return null;
  }
}
