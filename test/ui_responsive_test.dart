import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:capylingo/core/theme/app_theme.dart';
import 'package:capylingo/core/widgets/app_chrome.dart';
import 'package:capylingo/screens/welcome/welcome_screen.dart';
import 'package:capylingo/screens/main_navigation_screen.dart';
import 'package:capylingo/providers/curriculum_provider.dart';
import 'package:capylingo/services/curriculum_generator_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final loader = FontLoader('CapySans');
    for (final name in ['regular', 'medium', 'bold', 'black']) {
      loader.addFont(
        Future.value(
          ByteData.sublistView(
            File('assets/fonts/roboto-$name.ttf').readAsBytesSync(),
          ),
        ),
      );
    }
    await loader.load();
    final icons = FontLoader('MaterialIcons');
    icons.addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
    // Decode the real bundled artwork outside the fake test clock.
    await AssetManifest.loadFromAssetBundle(rootBundle);
    final codec = await ui.instantiateImageCodec(
      File('assets/images/capy_cutout.png').readAsBytesSync(),
    );
    final frame = await codec.getNextFrame();
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.putIfAbsent(
      AssetBundleImageKey(
        bundle: rootBundle,
        name: 'assets/images/capy_cutout.png',
        scale: 1,
      ),
      () => OneFrameImageStreamCompleter(
        Future.value(ImageInfo(image: frame.image)),
      ),
    );
    codec.dispose();
  });
  for (final size in [
    const Size(320, 640),
    const Size(390, 844),
    const Size(768, 1024),
    const Size(1440, 1000),
  ]) {
    testWidgets('Welcome and all navigation tabs fit ${size.width.toInt()}px', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      AppMotion.enabled.value = false;
      addTearDown(() => AppMotion.enabled.value = true);
      final boundary = GlobalKey();
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container
          .read(curriculumProvider.notifier)
          .setCurriculum(
            CurriculumGeneratorService.getFallbackCurriculum(
              CurriculumGeneratorService.defaultSurvey,
            ),
          );
      Widget wrap(Widget child) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light,
          home: MediaQuery(
            data: MediaQueryData(size: size, disableAnimations: true),
            child: RepaintBoundary(key: boundary, child: child),
          ),
        ),
      );
      Future<void> capture(String name) async {
        if (!const bool.fromEnvironment('CAPTURE_UI')) return;
        await tester.runAsync(() async {
          final render =
              boundary.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image = await render.toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          File(
            '.ui-review/$name-${size.width.toInt()}.png',
          ).writeAsBytesSync(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }

      await tester.pumpWidget(wrap(const WelcomeScreen()));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      await capture('welcome');
      await tester.pumpWidget(wrap(const MainNavigationScreen()));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      await capture('home');
      for (final (label, name) in [
        ('Từ vựng', 'vocab'),
        ('Luyện nói', 'chat'),
        ('Dịch', 'translate'),
        ('Hồ sơ', 'profile'),
      ]) {
        await tester.tap(find.text(label));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(
          tester.takeException(),
          isNull,
          reason: '$label at ${size.width}',
        );
        await capture(name);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  }
}
