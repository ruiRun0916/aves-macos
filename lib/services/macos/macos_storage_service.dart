import 'dart:io';
import 'dart:typed_data';

import 'package:aves/ref/mime_types.dart';
import 'package:aves/services/macos/macos_image_header.dart';
import 'package:aves/services/storage_permission_service.dart';
import 'package:aves/services/storage_service.dart';
import 'package:aves_model/aves_model.dart';
import 'package:path/path.dart' as p;

class MacosStorageService implements StorageService {
  static String get _home => Platform.environment['HOME'] ?? '/Users';

  @override
  Future<Map<String, int>> getDataUsage() async => {};

  @override
  Future<Set<StorageVolume>> getStorageVolumes() async {
    return {
      StorageVolume(
        path: _home,
        description: 'Macintosh HD',
        isEmulated: false,
        isPrimary: true,
        isRemovable: false,
        mediaStoreVolumeName: 'external_primary',
        owner: null,
        state: 'mounted',
        storageUuid: null,
        uuid: null,
      ),
    };
  }

  @override
  Future<String> getExternalCacheDirectory() async {
    final dir = Directory(p.join(_home, 'Library', 'Caches', 'aves'));
    await dir.create(recursive: true);
    return dir.path;
  }

  @override
  Future<Set<String>> getUntrackedTrashPaths(Iterable<String> knownPaths) async => {};

  @override
  Future<Set<String>> getUntrackedVaultPaths(String vaultName, Iterable<String> knownPaths) async => {};

  @override
  Future<String> getVaultRoot() async {
    final dir = Directory(p.join(_home, 'Library', 'Application Support', 'aves', 'vaults'));
    await dir.create(recursive: true);
    return dir.path;
  }

  @override
  Future<int?> getFreeSpace(StorageVolume volume) async => null;

  @override
  Future<int> deleteEmptyRegularDirectories(Set<String> dirPaths) async {
    var deleted = 0;
    for (final path in dirPaths) {
      try {
        final dir = Directory(path);
        if (dir.existsSync() && dir.listSync().isEmpty) {
          await dir.delete();
          deleted++;
        }
      } catch (_) {}
    }
    return deleted;
  }

  @override
  Future<bool> deleteTempDirectory() async => true;

  @override
  Future<bool> deleteExternalCache() async {
    try {
      final dir = Directory(await getExternalCacheDirectory());
      if (dir.existsSync()) {
        await dir.delete(recursive: true);
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool?> createFile({
    String? dirPath,
    required String basename,
    required String mimeType,
    required Uint8List bytes,
    bool reportErrors = true,
  }) async {
    try {
      final targetDir = dirPath ?? p.join(_home, 'Downloads');
      await Directory(targetDir).create(recursive: true);
      final targetPath = p.join(targetDir, '$basename${MimeTypes.extensionFor(mimeType)}');
      await File(targetPath).writeAsBytes(bytes, flush: true);
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<Uint8List> openFile([String? mimeType]) async => Uint8List(0);

  @override
  Future<bool?> copyFile({
    required String basename,
    required String mimeType,
    required String sourceUri,
  }) async {
    try {
      final srcPath = macosUriToPath(sourceUri);
      final targetDir = p.join(_home, 'Downloads');
      await Directory(targetDir).create(recursive: true);
      final targetPath = p.join(targetDir, '$basename${MimeTypes.extensionFor(mimeType)}');
      await File(srcPath).copy(targetPath);
      return true;
    } catch (_) {
      return false;
    }
  }
}

class MacosStoragePermissionService implements StoragePermissionService {
  @override
  Future<Map<VolumeRelativeDirectory, List<StorageApi>>> getEditionApis(Iterable<String> dirPaths, {required bool insertion}) async {
    final home = Platform.environment['HOME'] ?? '/';
    return {
      for (final path in dirPaths)
        VolumeRelativeDirectory(
          volumePath: home,
          relativeDir: path.startsWith(home) ? path.substring(home.length).replaceFirst(RegExp('^/'), '') : path,
        ): const [StorageApi.file],
    };
  }

  @override
  Future<VolumeRelativeDirectory?> getSafDirectoryToRequest(String dirPath) async => null;

  @override
  Future<List<String>> getSafGrantedDirectories() async => [];

  @override
  Future<void> revokeSafDirectoryAccess(String dirPath) async {}

  @override
  Future<bool> requestSafMediaDirectoryAccess(String path) async => true;

  @override
  Future<String?> requestSafAnyDirectoryAccess() async => null;

  @override
  Future<bool> canRequestMediaStoreBulkAccess() async => false;

  @override
  Future<bool> requestMediaStoreWriteAccess(List<String> uris, List<String> mimeTypes, List<String> paths) async => true;
}
