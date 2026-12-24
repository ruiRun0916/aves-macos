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
    return <String, Object?>{
      EntryFields.id: entry.id,
      EntryFields.mimeType: entry.mimeType,
      EntryFields.dateMillis: entry.dateModifiedMillis ?? 0,
      EntryFields.flags: flags,
      EntryFields.rotationDegrees: 0,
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
  Future<AvesXmp?> getXmp(AvesEntry entry) async => null;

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
  Future<Map<String, Object?>> rotate(AvesEntry entry, List<String> c2paActions, {required bool clockwise}) async => {};

  @override
  Future<Map<String, Object?>> flip(AvesEntry entry, List<String> c2paActions) async => {};

  @override
  Future<Map<String, Object?>> editExifDate(AvesEntry entry, List<String> c2paActions, DateModifier modifier) async => {};

  @override
  Future<Map<String, Object?>> editMetadata(
    AvesEntry entry,
    List<String> c2paActions,
    Map<MetadataType, dynamic> modifier, {
    bool autoCorrectTrailerOffset = true,
  }) async => {};

  @override
  Future<Map<String, Object?>> removeTrailerVideo(AvesEntry entry, List<String> c2paActions) async => {};

  @override
  Future<Map<String, Object?>> removeTypes(AvesEntry entry, List<String> c2paActions, Set<MetadataType> types) async => {};
}
