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
               barContentAnimation: Duration(milliseconds: 140),
               expansionTileAnimation: Duration(milliseconds: 140),
               formTransition: Duration(milliseconds: 120),
               formTextStyleTransition: Duration(milliseconds: 140),
               textDiffAnimation: Duration(milliseconds: 100),
               chartTransition: Duration(milliseconds: 180),
               iconAnimation: Duration(milliseconds: 140),
               staggeredAnimation: Duration.zero,
               staggeredAnimationPageTarget: Duration.zero,
               quickChooserAnimation: Duration(milliseconds: 80),
               tvImageFocusAnimation: Duration(milliseconds: 100),
               viewerRouteTransitionDuration: Duration(milliseconds: 140),
               viewerHorizontalPageScrollAnimation: Duration(milliseconds: 120),
             );
           }
           return DurationsData();
         },
       );
}
