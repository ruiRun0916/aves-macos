import 'package:aves/model/settings/settings.dart';
import 'package:aves/model/source/collection_source.dart';
import 'package:aves/theme/themes.dart';
import 'package:aves/widgets/settings/language/locales.dart';
import 'package:aves/widgets/settings/settings_desktop_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('render new System Settings UI', (tester) async {
    SharedPreferences.setMockInitialValues({
      'aves_macos_selected_folders_v1': ['/Users/fufu/Desktop'],
    });
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<Settings>.value(value: settings),
        ],
        child: MaterialApp(
          theme: Themes.lightTheme(const Color(0xFF007AFF), false, KnownLocale.english),
          home: const SettingsDesktopPage(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/settings_new_ui.png'),
    );
  });
}
