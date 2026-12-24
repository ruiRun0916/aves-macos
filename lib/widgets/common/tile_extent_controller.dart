import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:aves/model/settings/settings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:leak_tracker/leak_tracker.dart';

class TileExtentController({
  required final String? settingsRouteKey,
  final int columnCountMin = 2,
  required final int columnCountDefault,
  required final double extentMin,
  required final double extentMax,
  required final double spacing,
  required final double horizontalPadding,
}) {
  static const double _defaultExtent = 0;

  final ValueNotifier<double> extentNotifier = ValueNotifier(_defaultExtent);
  double userPreferredExtent = _defaultExtent;
  Size _viewportSize = Size.zero;
  final Set<StreamSubscription> _subscriptions = {};
  final Set<VoidCallback> _beforeZoomListeners = {};

  void addBeforeZoomListener(VoidCallback listener) => _beforeZoomListeners.add(listener);

  void removeBeforeZoomListener(VoidCallback listener) => _beforeZoomListeners.remove(listener);

  /// Optional macOS GPU zoom-morph hook invoked SYNCHRONOUSLY right before
  /// [extentNotifier] jumps to a new column extent, allowing a zero-copy GPU
  /// snapshot to cross-zoom smoothly at 120fps without per-frame O(N) relayouts!
  void Function(double oldExtent, double newExtent)? onBeforeExtentZoom;

  Size get viewportSize => _viewportSize;

  double get _settingsTileExtent => settingsRouteKey != null ? settings.getTileExtent(settingsRouteKey!) : _defaultExtent;

  set _settingsTileExtent(double v) {
    if (settingsRouteKey != null) settings.setTileExtent(settingsRouteKey!, v);
  }

  this {
    if (kFlutterMemoryAllocationsEnabled) {
      LeakTracking.dispatchObjectCreated(
        library: 'aves',
        className: '$TileExtentController',
        object: this,
      );
    }
    userPreferredExtent = _settingsTileExtent;
    if (settingsRouteKey != null) {
      _subscriptions.add(settings.updateTileExtentStream.listen((_) => _onSettingsChanged()));
    }
  }

  void dispose() {
    onBeforeExtentZoom = null;
    _beforeZoomListeners.clear();
    if (kFlutterMemoryAllocationsEnabled) {
      LeakTracking.dispatchObjectDisposed(object: this);
    }
    extentNotifier.dispose();
    _subscriptions
      ..forEach((sub) => sub.cancel())
      ..clear();
  }

  void _onSettingsChanged() {
    if (userPreferredExtent != _settingsTileExtent) {
      _update(fromUserZoom: true);
    }
  }

  void setViewportSize(Size viewportSize) {
    final viewportSizeMin = Size.square(extentMin * columnCountMin);
    final newViewportSize = Size(
      max(viewportSize.width, viewportSizeMin.width).roundToDouble(),
      max(viewportSize.height, viewportSizeMin.height).roundToDouble(),
    );
    if (_viewportSize != newViewportSize) {
      _viewportSize = newViewportSize;
      _update(fromUserZoom: false);
    }
  }

  double setUserPreferredColumnCount(int columnCount) => _update(
        userPreferredExtent: _extentForColumnCount(columnCount),
        fromUserZoom: true,
      );

  double setUserPreferredExtent(double extent) => _update(
        userPreferredExtent: extent.roundToDouble(),
        fromUserZoom: true,
      );

  /// Steps column count by [delta] (negative = larger tiles / fewer columns,
  /// positive = smaller tiles / more columns) triggering a 120fps GPU zoom morph on macOS.
  double stepColumnCount(int delta) {
    final (minCols, maxCols) = effectiveColumnRange;
    final currentCols = _effectiveColumnCountForExtent(extentNotifier.value);
    final nextCols = (currentCols + delta).clamp(minCols, maxCols);
    if (nextCols == currentCols) return extentNotifier.value;
    return setUserPreferredColumnCount(nextCols);
  }

  double _update({double? userPreferredExtent, bool fromUserZoom = false}) {
    final preferredExtent = userPreferredExtent ?? _settingsTileExtent;
    final targetExtent = preferredExtent > 0 ? preferredExtent : extentNotifier.value;

    final columnCount = _effectiveColumnCountForExtent(targetExtent);
    final newExtent = _extentForColumnCount(columnCount).clamp(effectiveExtentMin, effectiveExtentMax);

    if (this.userPreferredExtent != preferredExtent) {
      this.userPreferredExtent = preferredExtent;
      _settingsTileExtent = preferredExtent;
    }

    final oldExtent = extentNotifier.value;
    if ((oldExtent - newExtent).abs() >= 0.5) {
      if (Platform.isMacOS && fromUserZoom && oldExtent > 0) {
        for (final listener in List<VoidCallback>.of(_beforeZoomListeners)) {
          listener();
        }
        onBeforeExtentZoom?.call(oldExtent, newExtent);
      }
      extentNotifier.value = newExtent;
    }
    return newExtent;
  }

  double _extentMax() => min(extentMax, (viewportSize.shortestSide - (horizontalPadding * 2) - spacing * (columnCountMin - 1)) / columnCountMin);

  double _columnCountForExtent(double extent) => (viewportSize.width - (horizontalPadding * 2) + spacing) / (extent + spacing);

  double _extentForColumnCount(int columnCount) => (viewportSize.width - (horizontalPadding * 2) - spacing * (columnCount - 1)) / columnCount;

  int _effectiveColumnCountMin() => max(columnCountMin, _columnCountForExtent(_extentMax()).ceil());

  int _effectiveColumnCountMax() => max(columnCountMin, _columnCountForExtent(extentMin).floor());

  int _effectiveColumnCountForExtent(double extent) {
    if (extent > 0) {
      final columnCount = _columnCountForExtent(extent);
      final countMax = _effectiveColumnCountMax();
      final countMin = min(_effectiveColumnCountMin(), countMax);
      return columnCount.round().clamp(countMin, countMax);
    }
    return columnCountDefault;
  }

  double get effectiveExtentMin => min(_extentForColumnCount(_effectiveColumnCountMax()), effectiveExtentMax);

  double get effectiveExtentMax => _extentForColumnCount(_effectiveColumnCountMin());

  (int min, int max) get effectiveColumnRange => (_effectiveColumnCountMin(), _effectiveColumnCountMax());

  int get columnCount => _effectiveColumnCountForExtent(extentNotifier.value);

  Duration getTileAnimationDelay(Duration pageTarget) {
    final extent = extentNotifier.value;
    final columnCount = ((viewportSize.width - (horizontalPadding * 2) + spacing) / (extent + spacing)).round();
    final rowCount = (viewportSize.height + spacing) ~/ (extent + spacing);
    return pageTarget ~/ (columnCount + rowCount) * timeDilation;
  }
}
