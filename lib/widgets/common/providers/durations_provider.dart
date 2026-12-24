import 'dart:io';

import 'package:aves/model/settings/settings.dart';
import 'package:aves/theme/durations.dart';
import 'package:provider/provider.dart';

class DurationsProvider extends ProxyProvider<Settings, DurationsData> {
  new({
    super.key,
    super.child,
  }) : super(
         update: (context, settings, _) {
           if (!settings.animate) return DurationsData.noAnimation();
           if (Platform.isMacOS) {
             return DurationsData(
               barContentAnimation: const Duration(milliseconds: 260),
               expansionTileAnimation: const Duration(milliseconds: 240),
               formTransition: const Duration(milliseconds: 220),
               formTextStyleTransition: const Duration(milliseconds: 220),
               textDiffAnimation: const Duration(milliseconds: 180),
               chartTransition: const Duration(milliseconds: 260),
               iconAnimation: const Duration(milliseconds: 220),
               staggeredAnimation: Duration.zero,
               staggeredAnimationPageTarget: Duration.zero,
               quickChooserAnimation: const Duration(milliseconds: 160),
               tvImageFocusAnimation: const Duration(milliseconds: 200),
               viewerRouteTransitionDuration: const Duration(milliseconds: 280),
               viewerHorizontalPageScrollAnimation: const Duration(milliseconds: 240),
             );
           }
           return DurationsData();
         },
       );
}
