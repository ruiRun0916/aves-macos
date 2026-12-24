import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aves/image_providers/region_provider.dart';
import 'package:aves/image_providers/thumbnail_provider.dart';
import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/entry/extensions/keys.dart';
import 'package:aves/model/entry/origins.dart';
import 'package:aves/services/common/service_policy.dart';
import 'package:aves/services/macos/macos_image_header.dart';
import 'package:aves/services/media/media_fetch_service.dart';
import 'package:aves_report/aves_report.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

class MacosMediaFetchService implements MediaFetchService {
  @override
  Future<AvesEntry?> getEntry(String uri, String? mimeType, {bool allowUnsized = false}) async {
    final path = macosUriToPath(uri);
    final file = File(path);
    if (!file.existsSync()) return null;

    final resolvedMime = mimeType ?? macosMimeTypeForPath(path);
    if (resolvedMime == null) return null;

    final stat = await file.stat();
    final header = resolvedMime.startsWith('image/') ? MacosImageHeader.readSync(path) : null;
    final fields = <String, Object?>{
      EntryFields.uri: Uri.file(path).toString(),
      EntryFields.path: path,
      EntryFields.contentId: macosContentIdForPath(path),
      EntryFields.mimeType: resolvedMime,
      EntryFields.width: header?.width ?? 0,
      EntryFields.height: header?.height ?? 0,
      EntryFields.rotationDegrees: 0,
      EntryFields.sizeBytes: stat.size,
      EntryFields.title: p.basenameWithoutExtension(path),
      EntryFields.dateAddedSecs: stat.changed.millisecondsSinceEpoch ~/ 1000,
      EntryFields.dateModifiedMillis: stat.modified.millisecondsSinceEpoch,
      EntryFields.sourceDateTakenMillis: stat.modified.millisecondsSinceEpoch,
      EntryFields.durationMillis: null,
      EntryFields.trashed: 0,
      EntryFields.origin: EntryOrigins.mediaStoreContent,
    };
    AvesEntry.normalizeMimeTypeFields(fields);
    return AvesEntry.fromMap(fields);
  }

  @override
  Future<Uint8List> getOriginalBytes(AvesEntry entry) async {
    final path = entry.path ?? macosUriToPath(entry.uri);
    final file = File(path);
    if (!file.existsSync()) {
      throw UnreportedStateError('file not found: $path');
    }
    return await file.readAsBytes();
  }

  @override
  Future<ui.Codec> getFullImage({
    required bool decoded,
    required ImageRequest request,
    required ImageDecoderCallback decode,
  }) async {
    final path = macosUriToPath(request.uri);
    final file = File(path);
    if (!file.existsSync()) {
      throw UnreportedStateError('file not found: $path');
    }
    final bytes = await file.readAsBytes();
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    return decode(buffer);
  }

  @override
  Future<ui.Codec> getRegion({
    required bool decoded,
    required RegionProviderKey request,
    required ImageDecoderCallback decode,
    Object? taskKey,
    int? priority,
  }) {
    return platformServicePolicy.call(
      () async {
        final path = macosUriToPath(request.uri);
        final bytes = await File(path).readAsBytes();
        final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
        return decode(buffer);
      },
      priority: priority ?? ServiceCallPriority.getRegion,
      key: taskKey,
    );
  }

  @override
  Future<ui.Codec> getThumbnail({
    required bool decoded,
    required ThumbnailProviderKey request,
    ImageDecoderCallback? decode,
    Object? taskKey,
    int? priority,
  }) {
    final extentDip = request.extent;
    return platformServicePolicy.call(
      () async {
        final path = macosUriToPath(request.uri);
        final file = File(path);
        if (!file.existsSync()) {
          throw UnreportedStateError('thumbnail file not found: $path');
        }
        final bytes = await file.readAsBytes();
        final targetPx = extentDip > 0 ? (extentDip * 2.0).round().clamp(128, 768) : 320;
        return ui.instantiateImageCodec(
          bytes,
          targetWidth: targetPx,
        );
      },
      priority: priority ?? (extentDip == 0 ? ServiceCallPriority.getFastThumbnail : ServiceCallPriority.getSizedThumbnail),
      key: taskKey,
    );
  }

  @override
  Future<void> clearDecoders() async {}

  @override
  Future<void> clearImageDiskCache() async {}

  @override
  Future<void> clearImageMemoryCache() async {}

  @override
  bool cancelRegion(Object taskKey) => platformServicePolicy.pause(taskKey, [ServiceCallPriority.getRegion]);

  @override
  bool cancelThumbnail(Object taskKey) => platformServicePolicy.pause(taskKey, [ServiceCallPriority.getFastThumbnail, ServiceCallPriority.getSizedThumbnail]);

  @override
  Future<T>? resumeLoading<T>(Object taskKey) => platformServicePolicy.resume<T>(taskKey);
}
