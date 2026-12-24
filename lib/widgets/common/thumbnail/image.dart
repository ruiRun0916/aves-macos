import 'dart:io';
import 'dart:math';

import 'package:aves/image_providers/thumbnail_provider.dart';
import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/entry/extensions/images.dart';
import 'package:aves/model/entry/extensions/props.dart';
import 'package:aves/model/settings/enums/entry_background.dart';
import 'package:aves/model/settings/settings.dart';
import 'package:aves/services/common/services.dart';
import 'package:aves/widgets/common/basic/insets.dart';
import 'package:aves/widgets/common/fx/checkered_decoration.dart';
import 'package:aves/widgets/common/fx/transition_image.dart';
import 'package:aves/widgets/common/grid/sections/mosaic/section_layout_builder.dart';
import 'package:aves/widgets/common/providers/media_query_data_provider.dart';
import 'package:aves/widgets/common/thumbnail/error.dart';
import 'package:aves_model/aves_model.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class const ThumbnailImage({
  super.key,
  required final AvesEntry entry,
  required final double extent,
  required final double devicePixelRatio,
  final bool progressive = true,
  final bool isMosaic = false,
  final BoxFit? fit,
  final bool showLoadingBackground = true,
  final ValueNotifier<bool>? cancellableNotifier,
  final Object? heroTag,
  final HeroPlaceholderBuilder? heroPlaceholderBuilder,
}) extends StatefulWidget {
  @override
  State<ThumbnailImage> createState() => _ThumbnailImageState();

  static Color computeLoadingBackgroundColor(int hashCode, Brightness brightness) {
    var rgb = 0x30 + hashCode % 0x20;
    if (brightness == Brightness.light) {
      rgb = 0xFF - rgb;
    }
    return Color.fromARGB(0xFF, rgb, rgb, rgb);
  }
}

class _ThumbnailImageState extends State<ThumbnailImage> with SingleTickerProviderStateMixin {
  final _providers = <_ConditionalImageProvider>[];
  _ProviderStream? _currentProviderStream;
  ImageInfo? _lastImageInfo;
  Object? _lastException;
  late final ImageStreamListener _streamListener;
  AnimationController? _fadeController;
  bool _loadedSynchronously = false;
  bool _inInitState = false;

  AvesEntry get entry => widget.entry;

  double get extent => widget.extent;

  bool get isMosaic => widget.isMosaic;

  static int _macosBucket(double extent) => (extent <= 0 || extent <= 190) ? 190 : 320;

  @override
  void initState() {
    super.initState();
    _streamListener = ImageStreamListener(_onImageLoad, onError: _onError);
    _inInitState = true;
    _registerWidget(widget);
    _inInitState = false;
  }

  @override
  void didUpdateWidget(covariant ThumbnailImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry != entry) {
      _unregisterWidget(oldWidget);
      _registerWidget(widget);
    } else if (Platform.isMacOS && _macosBucket(oldWidget.extent) != _macosBucket(extent)) {
      // Smoothly upgrade resolution bucket in-place WITHOUT flashing blank!
      _currentProviderStream?.stopListening();
      _currentProviderStream = null;
      _initProvider();
    }
  }

  @override
  void dispose() {
    _fadeController?.dispose();
    _fadeController = null;
    _unregisterWidget(widget);
    super.dispose();
  }

  void _registerWidget(ThumbnailImage widget) {
    final visualChangeNotifier = widget.entry.visualChangeNotifier;
    if (!visualChangeNotifier.isDisposed) {
      visualChangeNotifier.addListener(_onVisualChanged);
    }
    _initProvider();
  }

  void _unregisterWidget(ThumbnailImage widget) {
    widget.entry.visualChangeNotifier.removeListener(_onVisualChanged);
    _pauseProvider();
    _currentProviderStream?.stopListening();
    _currentProviderStream = null;
    _replaceImage(null, synchronousCall: true);
  }

  void _initProvider() {
    if (!entry.isDecodingSupported) return;

    _lastException = null;
    _providers.clear();

    if (Platform.isMacOS) {
      // Single-decode architecture on macOS with zero-flash cross-bucket RAM seeding:
      // If we zoom across the 190pt bucket boundary (384px <-> 640px), immediately show
      // any already-RAM-cached bucket synchronously (0ms, zero grey flash!) and silently
      // upgrade to the target bucket without fading or clearing.
      final target = entry.getThumbnail(extent: extent);
      final cached = entry.cachedThumbnails;
      final alreadyHasTarget = cached.any((p) => p.key == target.key);
      if (!alreadyHasTarget && cached.isNotEmpty) {
        _providers.add(_ConditionalImageProvider(cached.first));
      }
      _providers.add(_ConditionalImageProvider(target));
      _loadNextProvider();
      return;
    }

    final highQuality = entry.getThumbnail(extent: extent);
    ThumbnailProvider? lowQuality;
    if (widget.progressive && !entry.isSvg) {
      if (entry.isVideo) {
        final cached = entry.bestCachedThumbnail;
        final lowQualityExtent = cached.key.extent;
        if (lowQualityExtent > 0 && lowQualityExtent != extent) {
          lowQuality = cached;
        }
      } else {
        lowQuality = entry.getThumbnail();
      }
    }
    _providers.addAll([
      if (lowQuality != null)
        _ConditionalImageProvider(
          lowQuality,
        ),
      _ConditionalImageProvider(
        highQuality,
        _needSizedProvider,
      ),
    ]);
    _loadNextProvider();
  }

  void _loadNextProvider([ImageInfo? imageInfo]) {
    final nextIndex = _currentProviderStream == null ? 0 : (_providers.indexOf(_currentProviderStream!.provider) + 1);
    if (nextIndex < _providers.length) {
      final provider = _providers[nextIndex];
      if (provider.predicate?.call(imageInfo) ?? true) {
        _currentProviderStream?.stopListening();
        _currentProviderStream = _ProviderStream(provider, _streamListener);
        _currentProviderStream!.startListening();
      }
    }
  }

  void _onImageLoad(ImageInfo imageInfo, bool synchronousCall) {
    final wasEmpty = _lastImageInfo == null;
    _replaceImage(imageInfo, synchronousCall: synchronousCall || !wasEmpty);
    _loadNextProvider(imageInfo);
  }

  void _replaceImage(ImageInfo? imageInfo, {required bool synchronousCall}) {
    _lastImageInfo?.dispose();
    _lastImageInfo = imageInfo;
    if (imageInfo != null) {
      _loadedSynchronously = synchronousCall;
      if (Platform.isMacOS && !synchronousCall) {
        _fadeController ??= AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 140),
        );
        _fadeController!.forward(from: 0.0);
      } else {
        _fadeController?.value = 1.0;
      }
      if (mounted && !_inInitState) setState(() {});
    }
  }

  void _onError(Object exception, StackTrace? stackTrace) {
    if (!mounted) return;
    setState(() => _lastException = exception);
  }

  bool _needSizedProvider(ImageInfo? currentImageInfo) {
    if (currentImageInfo == null) return true;
    final currentImage = currentImageInfo.image;
    final sizedThreshold = extent * widget.devicePixelRatio;
    return sizedThreshold > min(currentImage.width, currentImage.height);
  }

  void _pauseProvider() async {
    if (widget.cancellableNotifier?.value ?? false) {
      final key = await _currentProviderStream?.provider.provider.obtainKey(ImageConfiguration.empty);
      if (key is ThumbnailProviderKey) {
        mediaFetchService.cancelThumbnail(key);
      }
    }
  }

  Color? _loadingBackgroundColor;

  Color loadingBackgroundColor(BuildContext context) {
    _loadingBackgroundColor ??= ThumbnailImage.computeLoadingBackgroundColor(entry.uri.hashCode, Theme.of(context).brightness);
    return _loadingBackgroundColor!;
  }

  @override
  Widget build(BuildContext context) {
    final animate = context.select<Settings, bool>((v) => v.animate);
    if (!entry.isDecodingSupported || _lastException != null) {
      return _buildError(context, animate);
    }

    final thumbnailHeight = extent;
    final double thumbnailWidth;
    if (isMosaic) {
      thumbnailWidth =
          thumbnailHeight *
          entry.displayAspectRatio.clamp(
            MosaicSectionLayoutBuilder.minThumbnailAspectRatio,
            MosaicSectionLayoutBuilder.maxThumbnailAspectRatio,
          );
    } else {
      thumbnailWidth = extent;
    }
    final canHaveAlpha = entry.canHaveAlpha;

    final fit = widget.fit ?? (entry.isSvg ? BoxFit.contain : BoxFit.cover);
    final imageInfo = _lastImageInfo;
    Widget image;
    if (imageInfo == null) {
      image = Container(
        color: widget.showLoadingBackground ? loadingBackgroundColor(context) : Colors.transparent,
        width: thumbnailWidth,
        height: thumbnailHeight,
      );
    } else {
      image = Selector<Settings, EntryBackground>(
        selector: (context, s) => s.imageBackground,
        builder: (context, background, child) {
          final backgroundColor = canHaveAlpha && background.isColor ? background.color : null;

          if (canHaveAlpha && background == EntryBackground.checkered) {
            return LayoutBuilder(
              builder: (context, constraints) {
                final availableSize = constraints.biggest;
                final fitSize = applyBoxFit(fit, entry.displaySize, availableSize).destination;
                final offset = (fitSize / 2 - availableSize / 2) as Offset;
                final child = CustomPaint(
                  painter: CheckeredPainter(checkSize: extent / 8, offset: offset),
                  child: RawImage(
                    image: imageInfo.image,
                    debugImageLabel: imageInfo.debugLabel,
                    width: fitSize.width,
                    height: fitSize.height,
                    scale: imageInfo.scale,
                    fit: BoxFit.cover,
                    filterQuality: FilterQuality.medium,
                  ),
                );
                return constraints.isTight ? Center(child: child) : child;
              },
            );
          }

          return RawImage(
            image: imageInfo.image,
            debugImageLabel: imageInfo.debugLabel,
            width: thumbnailWidth,
            height: thumbnailHeight,
            scale: imageInfo.scale,
            color: backgroundColor,
            colorBlendMode: BlendMode.dstOver,
            fit: fit,
            filterQuality: FilterQuality.medium,
          );
        },
      );

      // Silky 140ms GPU fade-in ONLY for asynchronous loads (0ms instant on RAM cache hits)
      if (Platform.isMacOS && !_loadedSynchronously && _fadeController != null) {
        image = Stack(
          fit: StackFit.passthrough,
          children: [
            if (widget.showLoadingBackground)
              ColoredBox(color: loadingBackgroundColor(context)),
            FadeTransition(
              opacity: _fadeController!,
              child: image,
            ),
          ],
        );
      }
    }

    final heroTag = widget.heroTag;
    if (animate && heroTag != null) {
      final background = settings.imageBackground;
      final backgroundColor = background.isColor ? background.color : null;
      image = Hero(
        tag: heroTag,
        flightShuttleBuilder: (flightContext, animation, flightDirection, fromHeroContext, toHeroContext) {
          Widget child = TransitionImage(
            image: entry.bestCachedThumbnail,
            animation: animation,
            thumbnailFit: BoxFit.cover,
            viewerFit: BoxFit.contain,
            background: backgroundColor,
          );
          if (!settings.viewerUseCutout) {
            child = SafeCutoutArea(
              animation: animation,
              child: child,
            );
          }
          return child;
        },
        placeholderBuilder: widget.heroPlaceholderBuilder,
        transitionOnUserGestures: true,
        child: image,
      );
    }

    return image;
  }

  Widget _buildError(BuildContext context, bool animate) {
    Widget child = ErrorThumbnail(
      entry: entry,
      extent: extent,
    );

    final heroTag = widget.heroTag;
    if (animate && heroTag != null) {
      child = Hero(
        tag: heroTag,
        flightShuttleBuilder: (flightContext, animation, flightDirection, fromHeroContext, toHeroContext) {
          return MediaQueryDataProvider(
            child: DefaultTextStyle(
              style: DefaultTextStyle.of(toHeroContext).style,
              child: toHeroContext.widget,
            ),
          );
        },
        transitionOnUserGestures: true,
        child: child,
      );
    }

    return child;
  }

  void _onVisualChanged() async {
    _pauseProvider();
    _initProvider();
    setState(() {});
  }
}

class const _ConditionalImageProvider(
  final ImageProvider provider, [
  final bool Function(ImageInfo?)? predicate,
]);

class _ProviderStream(
  final _ConditionalImageProvider provider,
  final ImageStreamListener listener,
) {
  final ImageStream _stream = provider.provider.resolve(ImageConfiguration.empty);

  void startListening() => _stream.addListener(listener);

  void stopListening() => _stream.removeListener(listener);
}
