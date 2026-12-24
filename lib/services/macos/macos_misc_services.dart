import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aves/locale/aves_locale.dart';
import 'package:aves/model/app_inventory.dart';
import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/filters/filters.dart';
import 'package:aves/services/app_profile_service.dart';
import 'package:aves/services/app_service.dart';
import 'package:aves/services/device_service.dart';
import 'package:aves/services/geocoding_service.dart';
import 'package:aves/services/macos/macos_image_header.dart';
import 'package:aves/services/media/embedded_data_service.dart';
import 'package:aves/services/media/media_session_service.dart';
import 'package:aves/services/security_service.dart';
import 'package:aves/services/window_service.dart';
import 'package:aves_video/aves_video.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:latlong2/latlong.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart' as ul;

// MARK: - DeviceService

class MacosDeviceService extends DeviceService {
  @override
  Future<PackageInfo> getPackageInfo() => PackageInfo.fromPlatform();

  @override
  Future<AndroidDeviceInfo> getAndroidInfo() {
    throw UnsupportedError('AndroidDeviceInfo is not available on macOS');
  }

  @override
  Future<bool> canAuthenticateUser() async => false;

  @override
  Future<Map<String, Object?>> getCapabilities() async => const {
    'canPinShortcut': false,
    'canRenderSubdivisionFlagEmojis': true,
    'canRequestMediaManagementPermission': false,
    'canRequestNotificationPermission': false,
    'hasGeocoder': false,
    'hasStrongBox': false,
    'isDynamicColorAvailable': true,
    'showPinShortcutFeedback': false,
    'supportC2pa': false,
    'supportEdgeToEdgeUIMode': false,
    'supportPictureInPicture': false,
  };

  @override
  Future<List<ui.Locale>> getLocales() async => PlatformDispatcher.instance.locales;

  @override
  Future<void> setLocaleConfig(List<ui.Locale> locales) async {}

  @override
  Future<int?> getFirstDayOfWeekIndex() async => 1;

  @override
  Future<int> getMediaPerformanceClass() async => 0;

  @override
  Future<double?> getWidgetCornerRadiusPx() async => null;

  @override
  Future<bool> isLocked() async => false;

  @override
  Future<bool> isSystemFilePickerEnabled() async => true;

  @override
  Future<bool> isMediaManagementGranted() async => true;

  @override
  Future<void> requestMediaManagementPermission() async {}

  @override
  Future<int?> getAvailableProcessors() async => Platform.numberOfProcessors;

  @override
  Future<Map<MemorySizeType, int?>> getHeapSizes(Set<MemorySizeType> types) async => {};

  @override
  Future<Map<MemorySizeType, int?>> getRamSizes(Set<MemorySizeType> types) async => {};

  @override
  Future<Map<String, int?>> getMemoryClasses() async => {};

  @override
  Future<void> requestGarbageCollection() async {}
}

// MARK: - AppService

class MacosAppService implements AppService {
  @override
  Future<Set<Package>> getPackages() async => {};

  @override
  Future<ui.ImageDescriptor?> getAppIcon(String packageName, double size) async => null;

  @override
  Future<bool> copyToClipboard({String? label, String? text, List<String>? uris}) async {
    final value = text ?? uris?.map(macosUriToPath).join('\n');
    if (value == null) return false;
    await Clipboard.setData(ClipboardData(text: value));
    return true;
  }

  @override
  Future<Map<String, Object?>> edit(String uri, String mimeType) async {
    final path = macosUriToPath(uri);
    await Process.run('open', [path]);
    return {};
  }

  @override
  Future<bool> open(String uri, String mimeType, {required bool forceChooser}) async {
    final path = macosUriToPath(uri);
    final res = await Process.run('open', [path]);
    return res.exitCode == 0;
  }

  @override
  Future<bool> openMap(LatLng latLng) async {
    final uri = Uri.parse('https://maps.apple.com/?ll=${latLng.latitude},${latLng.longitude}');
    return ul.launchUrl(uri);
  }

  @override
  Future<bool> setAs(String uri, String mimeType) async => false;

  @override
  Future<bool> shareEntries(Iterable<AvesEntry> entries) async {
    final paths = entries.map((e) => e.path ?? macosUriToPath(e.uri)).toList();
    if (paths.isEmpty) return false;
    final res = await Process.run('open', ['-R', paths.first]);
    return res.exitCode == 0;
  }

  @override
  Future<bool> shareSingle(String uri, String mimeType) async {
    final res = await Process.run('open', ['-R', macosUriToPath(uri)]);
    return res.exitCode == 0;
  }

  @override
  Future<void> pinToHomeScreen(
    String label,
    AvesEntry? coverEntry, {
    required String route,
    Set<CollectionFilter>? filters,
    String? path,
    String? viewUri,
    String? geoUri,
  }) async {}
}

// MARK: - WindowService

class MacosWindowService implements WindowService {
  @override
  Future<bool> isActivity() async => true;

  @override
  Future<void> keepScreenOn(bool on) async {}

  @override
  Future<void> secureScreen(bool on) async {}

  @override
  Future<bool> isCrossWindowBlurEnabled() async => false;

  @override
  Future<bool> isInMultiWindowMode() async => false;

  @override
  Future<bool> isInPictureInPictureMode() async => false;

  @override
  Future<bool> isRotationLocked() async => true;

  @override
  Future<int> getOrientation() async => 0;

  @override
  Future<void> requestOrientation([Orientation? orientation]) async {}

  @override
  Future<bool> isCutoutAware() async => false;

  @override
  Future<EdgeInsets> getCutoutInsets() async => EdgeInsets.zero;

  @override
  Future<bool> supportsWideGamut() async => true;

  @override
  Future<bool> supportsHdr() async => false;

  @override
  Future<bool> isInWideColorGamutMode() async => true;

  @override
  Future<bool> isInHdrMode() async => false;

  @override
  Future<double?> getDisplayHdrSdrRatio() async => null;

  @override
  Future<double?> getDesiredHdrHeadroom() async => null;

  @override
  Future<void> setColorMode({required bool wideColorGamut, required bool hdr, double? desiredHdrHeadroom}) async {}

  @override
  Future<bool> startGlobalDrag(String uri, String? label, Size shadowSize, Uint8List shadowBytes) async => false;
}

// MARK: - Remaining Platform Services

class MacosAppProfileService implements AppProfileService {
  @override
  Future<bool> canInteractAcrossProfiles() async => false;

  @override
  Future<bool> canRequestInteractAcrossProfiles() async => false;

  @override
  Future<bool> requestInteractAcrossProfiles() async => false;

  @override
  Future<String> getProfileSwitchingLabel() async => '';

  @override
  Future<void> switchProfile() async {}

  @override
  Future<List<String>> getTargetUserProfiles() async => [];
}

class MacosSecurityService implements SecurityService {
  static const _prefix = 'aves_macos_sec_';

  @override
  Future<bool> writeValue<T>(String key, T? value) async {
    final prefs = await SharedPreferences.getInstance();
    final fullKey = '$_prefix$key';
    if (value == null) return prefs.remove(fullKey);
    if (value is String) return prefs.setString(fullKey, value);
    if (value is int) return prefs.setInt(fullKey, value);
    if (value is bool) return prefs.setBool(fullKey, value);
    if (value is double) return prefs.setDouble(fullKey, value);
    return prefs.setString(fullKey, value.toString());
  }

  @override
  Future<T?> readValue<T>(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final val = prefs.get('$_prefix$key');
    return val is T ? val : null;
  }
}

class MacosGeocodingService implements GeocodingService {
  @override
  Future<List<Address>> getAddress(LatLng coordinates, AvesLocale locale) async => [];
}

class MacosEmbeddedDataService implements EmbeddedDataService {
  @override
  Future<Map> extractC2paResource(AvesEntry entry, String dataUri) async => {};

  @override
  Future<Map> extractExifThumbnail(AvesEntry entry) async => {};

  @override
  Future<Map> extractGoogleDeviceItem(AvesEntry entry, String dataUri) async => {};

  @override
  Future<Map> extractMotionPhotoImage(AvesEntry entry) async => {};

  @override
  Future<Map> extractMotionPhotoVideo(AvesEntry entry) async => {};

  @override
  Future<Map> extractJpegMpfItem(AvesEntry entry, int index) async => {};

  @override
  Future<Map> extractVideoEmbeddedPicture(AvesEntry entry) async => {};

  @override
  Future<Map> extractXmpDataProp(AvesEntry entry, List<Object?>? propPath, String? propMimeType) async => {};
}

class MacosMediaSessionService implements MediaSessionService {
  final StreamController<MediaCommandEvent> _controller = StreamController<MediaCommandEvent>.broadcast();

  @override
  Stream<MediaCommandEvent> get mediaCommands => _controller.stream;

  @override
  Future<void> update({
    required AvesEntry entry,
    required AvesVideoController controller,
    required bool canSkipToNext,
    required bool canSkipToPrevious,
  }) async {}

  @override
  Future<void> release() async {}
}
