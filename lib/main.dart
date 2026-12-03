import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/app_chrome.dart';
import 'screens/splash/app_startup_gate.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppMotion.load();
  runApp(const ProviderScope(child: CapyLingoApp()));
}

class CapyLingoApp extends StatelessWidget {
  const CapyLingoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CapyLingo',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      home: const AppStartupGate(),
      builder: (context, child) => ValueListenableBuilder<bool>(
        valueListenable: AppMotion.enabled,
        builder: (context, enabled, _) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations:
                !enabled || MediaQuery.disableAnimationsOf(context),
          ),
          child: child ?? const SizedBox.shrink(),
        ),
      ),
      scrollBehavior: const MaterialScrollBehavior().copyWith(
        scrollbars: false,
      ),
    );
  }
}
