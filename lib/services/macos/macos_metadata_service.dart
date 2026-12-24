import 'dart:convert';
import 'dart:io';

import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/entry/extensions/keys.dart';
import 'package:aves/model/media/geotiff.dart';
import 'package:aves/model/media/panorama.dart';
import 'package:aves/model/metadata/date_modifier.dart';
import 'package:aves/model/metadata/overlay.dart';
import 'package:aves/model/multipage.dart';
import 'package:aves/services/macos/macos_image_header.dart';
import 'package:aves/services/metadata/metadata_edit_service.dart';
import 'package:aves/services/metadata/metadata_fetch_service.dart';
import 'package:aves/services/metadata/xmp.dart';
import 'package:aves_model/aves_model.dart';
import 'package:flutter/painting.dart';
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

/// Persists edited XMP (tags, rating, title/description) for macOS in a fast local JSON store
/// without risking corruption of exotic anime image formats.
class MacosMetadataStore {
  static final MacosMetadataStore instance = MacosMetadataStore._();

  MacosMetadataStore._();

  Map<String, Map<String, Object?>> _cache = {};
  bool _loaded = false;

  File get _storeFile {
    final home = Platform.environment['HOME'] ?? '/tmp';
    final dir = Directory(p.join(home, 'Library', 'Application Support', 'aves'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File(p.join(dir.path, 'macos_metadata_v1.json'));
  }

  void ensureLoaded() {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = _storeFile;
      if (f.existsSync()) {
        final decoded = jsonDecode(f.readAsStringSync());
        if (decoded is Map) {
          _cache = decoded.map((k, v) => MapEntry(k.toString(), (v as Map).cast<String, Object?>()));
        }
      }
    } catch (_) {
      _cache = {};
    }
  }

  void _save() {
    try {
      _storeFile.writeAsStringSync(jsonEncode(_cache), flush: true);
    } catch (_) {}
  }

  Map<String, Object?>? get(String path) {
    ensureLoaded();
    return _cache[path];
  }

  void put(String path, Map<String, Object?> data) {
    ensureLoaded();
    _cache[path] = data;
    _save();
  }

  void migratePath(String oldPath, String newPath) {
    ensureLoaded();
    final existing = _cache.remove(oldPath);
    if (existing != null) {
      _cache[newPath] = existing;
      _save();
    }
  }

  void removePath(String path) {
    ensureLoaded();
    if (_cache.remove(path) != null) {
      _save();
    }
  }
}

class MacosMetadataFetchService implements MetadataFetchService {
  @override
  Future<Map> getContentCredentials(AvesEntry entry) async => {};

  @override
  Future<Map> getAllMetadata(AvesEntry entry) async {
    final path = entry.path ?? macosUriToPath(entry.uri);
    final file = File(path);
    if (!file.existsSync()) return {};

    final result = <String, Map<String, String>>{};
    final fileSection = <String, String>{
      'Path': path,
      'MIME Type': entry.mimeType,
      if (entry.sizeBytes != null) 'File Size': '${entry.sizeBytes} bytes',
      if (entry.width > 0 && entry.height > 0) 'Dimensions': '${entry.width} × ${entry.height}',
    };
    result['File'] = fileSection;

    final stored = MacosMetadataStore.instance.get(path);
    if (stored != null) {
      final xmpSection = <String, String>{};
      final subjects = stored['xmpSubjects'] as String?;
      if (subjects != null && subjects.isNotEmpty) xmpSection['Tags'] = subjects.replaceAll(';', ', ');
      final rating = stored['rating'] as int?;
      if (rating != null && rating != 0) xmpSection['Rating'] = '$rating';
      final title = stored['xmpTitle'] as String?;
      if (title != null && title.isNotEmpty) xmpSection['Title'] = title;
      if (xmpSection.isNotEmpty) result['XMP'] = xmpSection;
    }

    if (path.toLowerCase().endsWith('.png')) {
      final pngText = _readPngTextChunks(path);
      if (pngText.isNotEmpty) {
        result['PNG Text'] = pngText;
      }
    }
    return result;
  }

  @override
  Future<Map?> getCatalogMetadata(AvesEntry entry, {bool background = false}) async {
    final path = entry.path ?? macosUriToPath(entry.uri);
    final header = entry.mimeType.startsWith('image/') ? MacosImageHeader.readSync(path) : null;
    final flags = (header?.isAnimated ?? false) ? 1 : 0; // bit 0 = isAnimated
    final stored = MacosMetadataStore.instance.get(path);

    return <String, Object?>{
      EntryFields.id: entry.id,
      EntryFields.mimeType: entry.mimeType,
      EntryFields.dateMillis: entry.dateModifiedMillis ?? 0,
      EntryFields.flags: flags,
      EntryFields.rotationDegrees: 0,
      if (stored?['rating'] is int) EntryFields.rating: stored!['rating'],
      if (stored?['xmpSubjects'] is String) EntryFields.xmpSubjects: stored!['xmpSubjects'],
      if (stored?['xmpTitle'] is String) EntryFields.xmpTitle: stored!['xmpTitle'],
    };
  }

  @override
  Future<OverlayMetadata> getOverlayMetadata(AvesEntry entry, Set<MetadataSyntheticField> fields) async {
    return const OverlayMetadata();
  }

  @override
  Future<GeoTiffInfo?> getGeoTiffInfo(AvesEntry entry) async => null;

  @override
  Future<MultiPageInfo?> getMultiPageInfo(AvesEntry entry) async => null;

  @override
  Future<PanoramaInfo?> getPanoramaInfo(AvesEntry entry) async => null;

  @override
  Future<List<Map<String, dynamic>>?> getIptc(AvesEntry entry) async => null;

  @override
  Future<AvesXmp?> getXmp(AvesEntry entry) async {
    final path = entry.path ?? macosUriToPath(entry.uri);
    final stored = MacosMetadataStore.instance.get(path);
    final xmpStr = stored?['xmp'] as String?;
    if (xmpStr != null && xmpStr.isNotEmpty) {
      return AvesXmp(xmpString: xmpStr);
    }
    return null;
  }

  @override
  Future<bool> hasContentResolverProp(String prop) async => false;

  @override
  Future<String?> getContentResolverProp(AvesEntry entry, String prop) async => null;

  @override
  Future<(DateTime?, int?)> getDate(AvesEntry entry, MetadataField field) async => (null, null);

  @override
  Future<Map<String, Object?>> getFields(AvesEntry entry, Set<MetadataField> fields) async => {};

  Map<String, String> _readPngTextChunks(String path) {
    final map = <String, String>{};
    RandomAccessFile? raf;
    try {
      final file = File(path);
      final len = file.lengthSync();
      if (len < 16) return map;
      raf = file.openSync();
      final bytes = raf.readSync(len < 262144 ? len : 262144);
      if (bytes.length < 16 || bytes[0] != 0x89 || bytes[1] != 0x50 || bytes[2] != 0x4E || bytes[3] != 0x47) {
        return map;
      }
      var offset = 8;
      while (offset + 8 <= bytes.length) {
        final chunkLen = (bytes[offset] << 24) | (bytes[offset + 1] << 16) | (bytes[offset + 2] << 8) | bytes[offset + 3];
        final type = ascii.decode(bytes.sublist(offset + 4, offset + 8), allowInvalid: true);
        final start = offset + 8;
        final end = start + chunkLen;
        if (end > bytes.length) break;
        if (type == 'IDAT') break;
        if (type == 'tEXt') {
          final slice = bytes.sublist(start, end);
          final sep = slice.indexOf(0);
          if (sep > 0 && sep + 1 < slice.length) {
            final key = latin1.decode(slice.sublist(0, sep));
            final value = utf8.decode(slice.sublist(sep + 1), allowMalformed: true);
            if (key.isNotEmpty && value.isNotEmpty) {
              map[key] = value;
            }
          }
        }
        offset = end + 4;
      }
    } catch (_) {
    } finally {
      try {
        raf?.closeSync();
      } catch (_) {}
    }
    return map;
  }
}

class MacosMetadataEditService implements MetadataEditService {
  @override
  Future<Map<String, Object?>> rotate(AvesEntry entry, List<String> c2paActions, {required bool clockwise}) async {
    final path = entry.path ?? macosUriToPath(entry.uri);
    final degrees = clockwise ? '90' : '270';
    final res = await Process.run('/usr/bin/sips', ['-r', degrees, path]);
    if (res.exitCode != 0) return {};
    return _refreshImageFileFields(path);
  }

  @override
  Future<Map<String, Object?>> flip(AvesEntry entry, List<String> c2paActions) async {
    final path = entry.path ?? macosUriToPath(entry.uri);
    final res = await Process.run('/usr/bin/sips', ['-f', 'horizontal', path]);
    if (res.exitCode != 0) return {};
    return _refreshImageFileFields(path);
  }

  Future<Map<String, Object?>> _refreshImageFileFields(String path) async {
    PaintingBinding.instance.imageCache.clear();
    final stat = await File(path).stat();
    final header = MacosImageHeader.readSync(path);
    return {
      EntryFields.rotationDegrees: 0,
      EntryFields.isFlipped: false,
      if (header != null) EntryFields.width: header.width,
      if (header != null) EntryFields.height: header.height,
      EntryFields.dateModifiedMillis: stat.modified.millisecondsSinceEpoch,
      EntryFields.sizeBytes: stat.size,
    };
  }

  @override
  Future<Map<String, Object?>> editExifDate(AvesEntry entry, List<String> c2paActions, DateModifier modifier) async {
    final path = entry.path ?? macosUriToPath(entry.uri);
    final target = modifier.setDateTime;
    if (target != null) {
      try {
        await File(path).setLastModified(target);
        return {EntryFields.dateModifiedMillis: target.millisecondsSinceEpoch};
      } catch (_) {}
    }
    return {};
  }

  @override
  Future<Map<String, Object?>> editMetadata(
    AvesEntry entry,
    List<String> c2paActions,
    Map<MetadataType, dynamic> modifier, {
    bool autoCorrectTrailerOffset = true,
  }) async {
    final path = entry.path ?? macosUriToPath(entry.uri);
    final xmpPayload = modifier[MetadataType.xmp];
    String? xmpXml;
    if (xmpPayload is Map) {
      xmpXml = xmpPayload['xmp'] as String?;
    } else if (xmpPayload is String) {
      xmpXml = xmpPayload;
    }
    if (xmpXml == null || xmpXml.isEmpty) return {};

    final parsed = _parseXmpCatalogFields(xmpXml);
    MacosMetadataStore.instance.put(path, {
      'xmp': xmpXml,
      ...parsed,
    });

    return {
      EntryFields.dateModifiedMillis: entry.dateModifiedMillis ?? DateTime.now().millisecondsSinceEpoch,
    };
  }

  Map<String, Object?> _parseXmpCatalogFields(String xmpXml) {
    final result = <String, Object?>{};
    try {
      final doc = XmlDocument.parse(xmpXml);

      final tags = <String>[];
      for (final subj in doc.descendants.whereType<XmlElement>().where((e) => e.localName == 'subject')) {
        for (final li in subj.descendants.whereType<XmlElement>().where((e) => e.localName == 'li')) {
          final text = li.innerText.trim();
          if (text.isNotEmpty && !tags.contains(text)) {
            tags.add(text);
          }
        }
      }
      if (tags.isNotEmpty) {
        result['xmpSubjects'] = tags.join(';');
      }

      for (final elem in doc.descendants.whereType<XmlElement>()) {
        for (final attr in elem.attributes) {
          if (attr.localName == 'Rating') {
            final r = int.tryParse(attr.value.trim());
            if (r != null) result['rating'] = r;
          }
        }
        if (elem.localName == 'Rating') {
          final r = int.tryParse(elem.innerText.trim());
          if (r != null) result['rating'] = r;
        }
        if (elem.localName == 'title') {
          final li = elem.descendants.whereType<XmlElement>().where((e) => e.localName == 'li').firstOrNull;
          final t = (li?.innerText ?? elem.innerText).trim();
          if (t.isNotEmpty) result['xmpTitle'] = t;
        }
      }
    } catch (_) {}
    return result;
  }

  @override
  Future<Map<String, Object?>> removeTrailerVideo(AvesEntry entry, List<String> c2paActions) async => {};

  @override
  Future<Map<String, Object?>> removeTypes(AvesEntry entry, List<String> c2paActions, Set<MetadataType> types) async {
    final path = entry.path ?? macosUriToPath(entry.uri);
    if (types.contains(MetadataType.xmp)) {
      MacosMetadataStore.instance.removePath(path);
      return {EntryFields.dateModifiedMillis: entry.dateModifiedMillis ?? DateTime.now().millisecondsSinceEpoch};
    }
    return {};
  }
}
